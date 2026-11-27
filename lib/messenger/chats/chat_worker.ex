defmodule Messenger.Chats.ChatWorker do
  use GenServer, restart: :temporary
  require Logger

  alias Ecto
  alias Messenger.Accounts
  alias Messenger.Accounts.Billing
  alias Messenger.Ai.AiClient
  alias Messenger.Chats
  alias Messenger.ErrorSerializer
  alias Messenger.{ChatSupervisor, TaskSupervisor}

  @max_retries 3
  @retry_base_delay_ms 1_000
  @cancel_timeout_ms 2_000

  # --- Публичное API ---

  def start_generation(params) do
    case DynamicSupervisor.start_child(ChatSupervisor, {__MODULE__, params}) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, _pid}} -> {:error, :already_generating}
    end
  end

  def cancel_generation(chat_id) do
    case Registry.lookup(Messenger.AgentRegistry, {:chat_worker, chat_id}) do
      [{pid, _}] -> GenServer.cast(pid, :cancel)
      [] -> :ok
    end
  end

  def start_link(%{chat_id: chat_id} = params) do
    name = {:via, Registry, {Messenger.AgentRegistry, {:chat_worker, chat_id}}}
    GenServer.start_link(__MODULE__, params, name: name)
  end

  # --- Init ---

  @impl true
  def init(params) do
    state = %{
      chat_id: params.chat_id,
      user_id: params.user_id,
      ai_model: params.ai_model,
      ai_profile: params.ai_profile,
      context: params.context || [],
      summaries: params.summaries || "",
      content: params.content,
      temp_id: params.temp_id,
      request_id: params.request_id,
      generation_id: Ecto.UUID.generate(),
      estimated_prompt_cost: Decimal.new(0),
      attempt: 1,
      task_pid: nil,
      task_ref: nil,
      cancel_timer: nil,
      pending_cancel?: false,
      awaiting_down_for_retry?: false
    }

    {:ok, state, {:continue, :reserve_and_run}}
  end

  @impl true
  def handle_continue(:reserve_and_run, state) do
    estimated_cost =
      try do
        AiClient.estimate_prompt_cost(state)
      rescue
        e ->
          Logger.error("[ChatWorker] estimate failed: #{inspect(e)}")
          nil
      end

    cond do
      is_nil(estimated_cost) ->
        send_stream_error(state, :internal_error)
        {:stop, :normal, state}

      true ->
        state = %{state | estimated_prompt_cost: estimated_cost}
        do_reserve(state)
    end
  end

  defp do_reserve(state) do
    try do
      case Billing.reserve(state.user_id, self(), state.estimated_prompt_cost) do
        :ok ->
          run_task(state)

        {:error, :insufficient_funds} ->
          send_stream_error(state, :insufficient_funds)
          {:stop, :normal, state}

        {:error, :already_reserved} ->
          send_stream_error(state, :already_generating)
          {:stop, :normal, state}

        other ->
          Logger.error("[ChatWorker] unexpected reserve: #{inspect(other)}")
          send_stream_error(state, :billing_unavailable)
          {:stop, :normal, state}
      end
    catch
      :exit, reason ->
        Logger.error("[ChatWorker] Billing.reserve exited: #{inspect(reason)}")
        send_stream_error(state, :billing_unavailable)
        {:stop, :normal, state}
    end
  end

  # --- Streaming ---

  @impl true
  def handle_info({:sse_chunk, token}, state) do
    broadcast_to_ui(state.user_id, {:ai_token, %{
      chat_id: to_string(state.chat_id),
      token: token,
      ai_model_id: state.ai_model.id,
      client_msg_id: state.temp_id
    }})

    {:noreply, state}
  end

  # --- Терминальные сообщения AiClient ---

  @impl true
  def handle_info({:ai_success, payload, real_cost}, state) do
    finalize(state, payload, real_cost, false)
  end

  @impl true
  def handle_info({:ai_halted, %{content: ""}, _cost}, state) do
    cancel_cancel_timer(state)
    send_stream_error(state, :aborted_empty)
    {:stop, :normal, state}
  end

  @impl true
  def handle_info({:ai_halted, payload, cost}, state) do
    finalize(state, payload, cost, true)
  end

  @impl true
  def handle_info({:ai_error, reason}, state) do
    send_stream_error(state, reason)
    {:stop, :normal, state}
  end

  @impl true
  def handle_info({:ai_retriable, reason}, %{pending_cancel?: true} = state) do
    Logger.debug("[ChatWorker] retriable ignored (cancel pending): #{inspect(reason)}")
    {:noreply, state}
  end

  @impl true
  def handle_info({:ai_retriable, reason}, state) do
    if state.attempt < @max_retries do
      delay = state.attempt * @retry_base_delay_ms
      Logger.warning("[ChatWorker] retriable #{state.attempt}/#{@max_retries}: #{inspect(reason)}")
      Process.send_after(self(), :retry, delay)
      {:noreply, %{state | attempt: state.attempt + 1, awaiting_down_for_retry?: true}}
    else
      Logger.error("[ChatWorker] max retries exceeded: #{inspect(reason)}")
      send_stream_error(state, {:max_retries_exceeded, reason})
      {:stop, :normal, state}
    end
  end

  # --- DOWN ---

  @impl true
  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task_ref: ref} = state) do
    cond do
      state.pending_cancel? ->
        Logger.debug("[ChatWorker] task down during cancel: #{inspect(reason)}")
        send_cancelled(state)
        {:stop, :normal, state}

      state.awaiting_down_for_retry? ->
        {:noreply, %{state | task_pid: nil, task_ref: nil, awaiting_down_for_retry?: false}}

      state.attempt < @max_retries ->
        delay = state.attempt * @retry_base_delay_ms
        Logger.warning("[ChatWorker] unexpected task crash: #{inspect(reason)}")
        Process.send_after(self(), :retry, delay)
        {:noreply, %{state | attempt: state.attempt + 1, task_pid: nil, task_ref: nil}}

      true ->
        Logger.error("[ChatWorker] task crashed, retries exhausted: #{inspect(reason)}")
        send_stream_error(state, :ai_unavailable)
        {:stop, :normal, state}
    end
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(:retry, %{pending_cancel?: true} = state), do: {:noreply, state}
  @impl true
  def handle_info(:retry, state), do: run_task(state)

  @impl true
  def handle_info(:cancel_timeout, state) do
    if state.task_pid do
      Logger.info("[ChatWorker] cancel timeout, killing task #{inspect(state.task_pid)}")
      _ = Task.Supervisor.terminate_child(TaskSupervisor, state.task_pid)
    end

    send_cancelled(state)
    {:stop, :normal, state}
  end

  @impl true
  def handle_info(other, state) do
    Logger.debug("[ChatWorker] unexpected message: #{inspect(other)}")
    {:noreply, state}
  end

  # --- Cancel ---

  @impl true
  def handle_cast(:cancel, %{pending_cancel?: true} = state), do: {:noreply, state}

  @impl true
  def handle_cast(:cancel, state) do
    if state.task_pid do
      send(state.task_pid, :stop)
      timer = Process.send_after(self(), :cancel_timeout, @cancel_timeout_ms)
      {:noreply, %{state | pending_cancel?: true, cancel_timer: timer}}
    else
      send_cancelled(state)
      {:stop, :normal, state}
    end
  end

  #==================================================
  # ------------------- HELPERS ---------------------
  #==================================================

  defp run_task(state) do
    case spawn_ai_task(state) do
      {:ok, new_state} ->
        {:noreply, new_state}

      {:error, :exhausted} ->
        send_stream_error(state, :ai_unavailable)
        {:stop, :normal, state}
    end
  end

  defp spawn_ai_task(state) do
    worker_pid = self()

    case Task.Supervisor.start_child(TaskSupervisor, fn ->
      AiClient.execute_request(worker_pid, state)
    end) do
      {:ok, task_pid} ->
        ref = Process.monitor(task_pid)
        {:ok, %{state | task_pid: task_pid, task_ref: ref}}

      {:error, reason} ->
        Logger.error("[ChatWorker] spawn_ai_task failed: #{inspect(reason)}")

        if state.attempt < @max_retries do
          Process.send_after(self(), :retry, state.attempt * @retry_base_delay_ms)
          {:ok, %{state | attempt: state.attempt + 1, task_pid: nil, task_ref: nil}}
        else
          {:error, :exhausted}
        end
    end
  end

  defp finalize(state, payload, cost, aborted?) do
    cancel_cancel_timer(state)
    status =
      if aborted? == true do
        "aborted"
      else
        "completed"
      end

    attrs = %{
      ai_model_id: state.ai_model.id,
      request_id: state.request_id,
      generation_id: state.generation_id,
      content: payload.content,
      role: "assistant",
      is_aborted: aborted?,
      status: status,
      usage: Map.get(payload, :usage, %{})
    }

    result =
      try do
        {:ok, Accounts.finalize_transaction!(state.user_id, state.chat_id, attrs, cost)}
      rescue
        e ->
          Logger.error("[ChatWorker] finalize_transaction! crashed: #{inspect(e)}")
          {:error, {:finalize_failed, Exception.message(e)}}
      end

    case result do
      {:ok, {new_balance, message_id}} ->
        Billing.commit(state.user_id, self(), new_balance)

        # Помечаем completed сообщение так как ответ от модели успешный
        Chats.mark_message_completed!(state.request_id)

        broadcast_to_ui(state.user_id, {:ai_stream_done, %{
          chat_id: state.chat_id,
          client_msg_id: state.temp_id,
          message_id: message_id,
          ai_model_id: state.ai_model.id,
          content: payload.content,
          request_id: state.request_id,
          last_message: String.slice(payload.content, 0, 100),
          is_aborted: aborted?,
          balance_negative: Decimal.lt?(new_balance, Decimal.new(0)),
          balance_credits: new_balance
        }})

        {:stop, :normal, state}

      {:error, reason} ->
        # Ответ уже сгенерирован, но БД упала — фронт должен узнать, а не висеть
        send_stream_error(state, reason)
        {:stop, :normal, state}
    end
  end

  # Отправка «ОТМЕНА/ABORT» без сохранения - Task убит, контент отсутствует
  defp send_cancelled(state) do
    # Помечаем completed сообщение вызвавшее остановку стриминга
    Chats.mark_message_completed!(state.request_id)
    broadcast_to_ui(state.user_id, {:ai_stream_done, %{
      chat_id: state.chat_id,
      client_msg_id: state.temp_id,
      ai_model_id: state.ai_model.id,
      request_id: state.request_id,
      is_aborted: true
    }})
  end

  # Отправка ошибки в бродкаст
  defp send_stream_error(state, reason) do
    text_error = ErrorSerializer.serialize(reason)
    # Помечаем ошибкой сообщение вызвавшее ошибку
    Chats.mark_message_error!(state.request_id, text_error)
    broadcast_to_ui(state.user_id, {:ai_stream_error, %{
      chat_id: state.chat_id,
      ai_model_id: state.ai_model.id,
      client_msg_id: state.temp_id,
      request_id: state.request_id,
      reason: text_error
    }})
  end

  defp cancel_cancel_timer(%{cancel_timer: nil}), do: :ok

  defp cancel_cancel_timer(%{cancel_timer: ref}) do
    Process.cancel_timer(ref)
    :ok
  end

  defp broadcast_to_ui(user_id, event) do
    Phoenix.PubSub.broadcast(Messenger.PubSub, "user:#{user_id}:lobby", event)
  end
end