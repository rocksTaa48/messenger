defmodule Messenger.Accounts.Billing do
  alias Messenger.Accounts.Balance
  alias Messenger.CreditConverter
  use GenServer, restart: :temporary
  require Logger

  @idle_timeout :timer.minutes(5)

  def reserve(user_id, worker_pid, estimated_cost_usd) do
    pid = get_or_start(user_id)
    credits = CreditConverter.usd_to_credits(to_decimal(estimated_cost_usd))
    GenServer.call(pid, {:reserve, worker_pid, credits})
  end

  def refresh(user_id) do
    case Registry.lookup(Messenger.AgentRegistry, {:billing, user_id}) do
      [{pid, _}] -> GenServer.cast(pid, :refresh)
      [] -> :ok
    end
  end

  def commit(user_id, worker_pid, new_confirmed_balance) do
    case Registry.lookup(Messenger.AgentRegistry, {:billing, user_id}) do
      [{pid, _}] ->
        GenServer.cast(pid, {:commit, worker_pid, to_decimal(new_confirmed_balance)})

      [] ->
        :ok
    end
  end

  defp get_or_start(user_id) do
    case Registry.lookup(Messenger.AgentRegistry, {:billing, user_id}) do
      [{pid, _}] ->
        pid

      [] ->
        case DynamicSupervisor.start_child(Messenger.BillingSupervisor, {__MODULE__, user_id}) do
          {:ok, pid} -> pid
          {:error, {:already_started, pid}} -> pid
        end
    end
  end

  def start_link(user_id) do
    name = {:via, Registry, {Messenger.AgentRegistry, {:billing, user_id}}}
    GenServer.start_link(__MODULE__, user_id, name: name)
  end

  @impl true
  def init(user_id) do
    case Messenger.Accounts.get_user_balance(user_id) do
      %Balance{available_credits: credits} ->
        {:ok, %{user_id: user_id, balance: credits || Decimal.new(0), reservations: %{}}, @idle_timeout}

      nil ->
        {:ok, %{user_id: user_id, balance: Decimal.new(0), reservations: %{}}, @idle_timeout}
    end
  end

  @impl true
  def handle_call({:reserve, worker_pid, _amount}, _from, %{reservations: res} = state)
      when is_map_key(res, worker_pid) do
    {:reply, {:error, :already_reserved}, state, @idle_timeout}
  end

  @impl true
  def handle_call({:reserve, worker_pid, amount}, _from, state) do
    total_reserved =
      state.reservations
      |> Map.values()
      |> Enum.reduce(Decimal.new(0), fn res, acc -> Decimal.add(acc, res.amount) end)

    available = Decimal.sub(state.balance, total_reserved)

    if Decimal.compare(available, amount) in [:gt, :eq] do
      ref = Process.monitor(worker_pid)
      new_reservations = Map.put(state.reservations, worker_pid, %{amount: amount, ref: ref})
      {:reply, :ok, %{state | reservations: new_reservations}, @idle_timeout}
    else
      {:reply, {:error, :insufficient_funds}, state, @idle_timeout}
    end
  end

  @impl true
  def handle_cast({:commit, worker_pid, new_balance}, state) do
    new_reservations = pop_and_demonitor(state.reservations, worker_pid)
    {:noreply, %{state | balance: new_balance, reservations: new_reservations}, @idle_timeout}
  end

  @impl true
  def handle_cast(:refresh, state) do
    new_balance =
      case Messenger.Accounts.get_user_balance(state.user_id) do
        %Balance{available_credits: c} when not is_nil(c) -> c
        _ -> Decimal.new(0)
      end

    {:noreply, %{state | balance: new_balance}, @idle_timeout}
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, worker_pid, reason}, state) do
    case Map.pop(state.reservations, worker_pid) do
      {nil, _} ->
        {:noreply, state, @idle_timeout}

      {%{ref: ref}, remaining} ->
        Logger.debug("[Billing] worker #{inspect(worker_pid)} died: #{inspect(reason)} — refund")
        Process.demonitor(ref, [:flush])
        {:noreply, %{state | reservations: remaining}, @idle_timeout}
    end
  end

  @impl true
  def handle_info(:timeout, state) do
    if map_size(state.reservations) == 0,
       do: {:stop, :normal, state},
       else: {:noreply, state, @idle_timeout}
  end

  defp pop_and_demonitor(reservations, pid) do
    case Map.pop(reservations, pid) do
      {nil, res} ->
        res

      {%{ref: ref}, res} ->
        Process.demonitor(ref, [:flush])
        res
    end
  end

  defp to_decimal(nil), do: Decimal.new(0)
  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(v) when is_integer(v) or is_binary(v), do: Decimal.new(v)
  defp to_decimal(v) when is_float(v), do: Decimal.from_float(v)
end