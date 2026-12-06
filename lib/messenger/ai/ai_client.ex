defmodule Messenger.Ai.AiClient do
  alias Messenger.Ai.OpenRouterClient
  @moduledoc """
  Чистый оркестратор ОДНОГО запроса к OpenRouter.
  Без GenServer, без PubSub, без ретраев — всё это живёт в ChatWorker.
  Отправляет сообщения в worker_pid:

    {:sse_chunk, chunk}
    {:ai_success, %{content, usage}, real_cost}
    {:ai_halted, %{content}, total_cost}
    {:ai_retriable, reason}
    {:ai_error, reason}
  """

  # --- Точка входа ---

  @doc """
  Оценка стоимости входящих данных (только input) для Billing.reserve.
  Точность ~±30%: OpenAI/Claude токенизируют ASCII примерно по 4 символа,
  Cyrillic/CJK — по 2. Для reserve переоценка безопаснее недооценки.
  """

  @image_token_estimate 1000 # ПОКА ТАК! ПОТОМ НАДО ПОМЕНЯТЬ НА РАСЧЕТЫ ИСХОДЯ ИЗ СТОИМОСТИ ВХОДЯЩЕЙ В МОДЕЛЬ


  def estimate_prompt_cost(%{
    ai_model: ai_model,
    ai_profile: ai_profile,
    context: context,
    summaries: summaries,
    content: content
  }) do
    system_text = (ai_profile && ai_profile.prompt && ai_profile.prompt.content) || ""
    summaries_text = summaries || ""

    context_tokens =
      Enum.reduce(context || [], 0, fn m, acc -> acc + estimate_tokens(m.content) end)

    total_tokens =
      estimate_tokens(system_text) +
        estimate_tokens(summaries_text) +
        context_tokens +
        estimate_tokens(content)

    cost_per_1m = to_decimal(ai_model.cost_per_1m_input)
    Decimal.div(Decimal.mult(cost_per_1m, Decimal.new(total_tokens)), Decimal.new(1_000_000))
  end

  @doc "Выполняет ОДИН запрос (без ретраев) и рапортует в worker_pid."
  def execute_request(worker_pid, state) do
    IO.inspect(state, label: "INPUT CHAT text2text checking image")
    client_attrs = %{
      "ai_model" => state.ai_model.openrouter_model_id,
      "ai_profile" => state.ai_profile,
      "summaries" => state.summaries || "",
      "context" => (state.context || []) ++ [%{role: "user", content: state.content}]
    }

    on_token = fn token -> send(worker_pid, {:sse_chunk, token}) end

    try do
      case OpenRouterClient.call_streaming(client_attrs, on_token) do
        {:ok, %{content: "", usage: _}} ->
          send(worker_pid, {:ai_error, :empty_response})

        {:ok, %{content: content, usage: usage}} ->
          send(worker_pid, {:ai_success, %{content: content, usage: usage},
            cost_from_usage(usage, state.ai_model)})

        {:halted, ""} ->
          send(worker_pid, {:ai_halted, %{content: ""}, Decimal.new(0)})

        {:halted, content} ->
          total =
            Decimal.add(
              state.estimated_prompt_cost,
              estimate_completion_cost(content, state.ai_model)
            )

          send(worker_pid, {:ai_halted, %{content: content}, total})

        {:retry, reason} ->
          send(worker_pid, {:ai_retriable, reason})

        {:error, reason} ->
          send(worker_pid, {:ai_error, reason})
      end
    rescue
      e ->
        send(worker_pid, {:ai_error, {:crash, Exception.message(e)}})
    end
  end

  # --- Token estimation ---

  @doc """
  ~4 ASCII chars/token, ~2 non-ASCII chars/token. Округление вверх.
  """

  def estimate_tokens(nil), do: 0
  def estimate_tokens(""), do: 0

  def estimate_tokens(parts) when is_list(parts) do
    Enum.reduce(parts, 0, fn
      %{"type" => "text", "text" => t}, acc -> acc + estimate_tokens(t)
      %{"type" => "image_url"}, acc -> acc + @image_token_estimate
      _, acc -> acc
    end)
  end

  def estimate_tokens(text) when is_binary(text) do
    {ascii, non_ascii} =
      text
      |> String.graphemes()
      |> Enum.reduce({0, 0}, fn g, {a, n} ->
        if byte_size(g) == 1, do: {a + 1, n}, else: {a, n + 1}
      end)

    div(ascii + 3, 4) + div(non_ascii + 1, 2)
  end

  def estimate_completion_cost(content, ai_model) do
    tokens = estimate_tokens(content)
    cost_per_1m = to_decimal(ai_model.cost_per_1m_output)
    Decimal.div(Decimal.mult(cost_per_1m, Decimal.new(tokens)), Decimal.new(1_000_000))
  end

  def cost_from_usage(%{"cost" => c}, _ai_model) when not is_nil(c), do: to_decimal(c)

  def cost_from_usage(%{"prompt_tokens" => p, "completion_tokens" => c}, ai_model)
       when is_integer(p) and is_integer(c) do
    in_cost =
      Decimal.div(
        Decimal.mult(to_decimal(ai_model.cost_per_1m_input), Decimal.new(p)),
        Decimal.new(1_000_000)
      )

    out_cost =
      Decimal.div(
        Decimal.mult(to_decimal(ai_model.cost_per_1m_output), Decimal.new(c)),
        Decimal.new(1_000_000)
      )

    Decimal.add(in_cost, out_cost)
  end

  def cost_from_usage(_, _), do: Decimal.new(0)

  #==================================================
  # ------------------- HELPERS ---------------------
  #==================================================

  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(nil), do: Decimal.new(0)
  defp to_decimal(i) when is_integer(i), do: Decimal.new(i)
  defp to_decimal(f) when is_float(f) do
    f
    |> Decimal.from_float()
    |> Decimal.round(8)
  end
  defp to_decimal(s) when is_binary(s) do
    case Decimal.parse(s) do
      {d, _} -> Decimal.round(d, 8)
      :error -> Decimal.new(0)
    end
  end
end