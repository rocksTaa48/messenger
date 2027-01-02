defmodule Messenger.AiProfiles do
  import Ecto.Query, warn: false
  alias Messenger.Repo
  alias Messenger.AiProfiles
  alias Messenger.AiProfiles.{Prompt, DefaultModel, AiModel, AiProfile}

  @tier_access %{
    "free"    => ["free"],
    "premium" => ["free", "premium"]
  }

  # Достаем дефолтный профиль доступный для пользователя по его "status"
  def get_default_user_ai_profile(user_status, expected_purpose) do
    AiProfile
    |> where(is_active: true, is_public: true, is_default: true)
    |> where(tier: ^user_status)
    |> where(purpose: ^expected_purpose)
    |> preload([:prompt])
    |> Repo.one()
  end

  # Достаем профиль по умолчанию для системных событий такие как naming, summary, title
  def get_default_system_user_ai_profile(purpose, tier) do
    AiProfile
    |> where(is_active: true)
    |> where(is_default: true)
    |> where([p], p.purpose == ^purpose and p.tier == ^tier)
    |> preload([:prompt])
    |> Repo.one()
  end

  # Достаем конкретный профиль по id
  def get_ai_profile(ai_profile_id) do
    AiProfile
    |> where(id: ^ai_profile_id)
    |> preload([:prompt])
    |> Repo.one()
  end

  # Достаем дефолтную модель доступную для пользователя по его "status" и "expected_type"
  def get_default_user_ai_model(user_status, expected_type) do
    AiModel
      |> where(tier: ^user_status, is_default: true, is_active: true, type: ^expected_type)
      |> Repo.one()
  end

  def get_default_user_transcript_ai_model do
    AiModel
    |> where(is_default: true, is_active: true, type: "transcript")
    |> Repo.one()
  end

  def get_available_user_ai_models(user_status, expected_type) do
    allowed_tiers = Map.get(@tier_access, user_status, ["free"])

    AiModel
    |> where([t], t.tier in ^allowed_tiers and t.is_active == true and t.type == ^expected_type)
    |> Repo.all()
  end

  # Достаем дефолтную модель для сервисного события, такое как summary или создание title
  def get_default_system_ai_model(task_type) do
    AiModel
    |> join(:inner, [m], d in DefaultModel, on: d.ai_model_id == m.id)
    |> where([_m, d], d.task == ^task_type)
    |> Repo.one()
  end

  def get_all_users_ai_models do
    AiModel
    |> where(is_active: true)
    |> Repo.all()
  end

  def get_all_users_llm_ai_models do
    AiModel
    |> where(is_active: true)
    |> where(type: "llm")
    |> Repo.all()
  end

  def get_all_users_image_ai_models do
    AiModel
    |> where(is_active: true)
    |> where(type: "image")
    |> Repo.all()
  end

  # Достаем конкретную модель по ID
  def get_ai_model(ai_model_id) do
    AiModel
      |> where(id: ^ai_model_id)
      |> Repo.one()
  end

end