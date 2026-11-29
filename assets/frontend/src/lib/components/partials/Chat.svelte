<script lang="ts">
    import { longPress } from '../../actions/longPress';
    import { createEventDispatcher } from 'svelte';
    // Импортируем наш стор
    import { appState } from '../../../stores/socketStore';
    import Icons from './Icons.svelte'
    import { Pin, Sparkles, Images } from 'lucide-svelte'

    // Принимаем объект чата сверху от родителя
    export let chat: any;

    $: aiModel = $appState.ai_models.find(m => String(m.id) === String(chat?.ai_model_id))

    // 🖼️ Image session detection — приоритет image_ai_model_id, fallback на флаг
    $: isImageSession = !!(chat?.image_ai_model_id || chat?.is_image_session);

    const dispatch = createEventDispatcher();

    function handleLongPress(event: CustomEvent) {
        dispatch('chatLongPress', { chat, originalEvent: event.detail.originalEvent });
    }
</script>

<!-- ПРИ КЛИКЕ МЫ УПРАВЛЯЕМ НАВИГАЦИЕЙ НА КЛИЕНТЕ -->
<div
        use:longPress={{ duration: 500, callback: handleLongPress }}
        on:click={() => appState.goTo({
    screen: 'inside_chat',
    params: {
      chat_id: chat.id.toString(),
      group_id: $appState.nav_context.params?.group_id || null
    }
  })}
        class="chat {isImageSession ? 'chat-image-session' : 'chat-text-session'} flex items-center gap-4 py-2.5 px-3
         border rounded-[24px] cursor-pointer transition-all active:scale-[0.99] relative
         {isImageSession
            ? 'bg-gradient-to-r from-fuchsia-500/[0.06] via-purple-500/[0.03] to-transparent border-purple-400/15 hover:from-fuchsia-500/[0.10] hover:via-purple-500/[0.05] hover:border-purple-400/25'
            : 'bg-gradient-to-r from-sky-500/[0.05] via-sky-400/[0.03] to-transparent border-sky-500/15 hover:from-sky-500/[0.09] hover:via-sky-400/[0.05] hover:border-sky-500/25'}"
>

    <!-- 🖼️ IMAGE SESSION — аватар с градиентом и мозаикой мини-фото -->
    {#if isImageSession}
        <div class="relative w-12 h-12 flex-shrink-0">
            <div class="w-full h-full rounded-2xl overflow-hidden relative
                        bg-gradient-to-br from-fuchsia-500 via-purple-600 to-indigo-700
                        shadow-lg shadow-purple-500/25 ring-1 ring-white/10">
                <!-- Мозаика "мини-фото" -->
                <svg class="absolute inset-0 w-full h-full" viewBox="0 0 48 48" xmlns="http://www.w3.org/2000/svg">
                    <rect x="4"    y="4"  width="14" height="12" rx="2.5" fill="rgba(255,255,255,0.28)"/>
                    <rect x="20"   y="4"  width="24" height="8"  rx="2.5" fill="rgba(255,255,255,0.18)"/>
                    <rect x="30"   y="14" width="14" height="14" rx="2.5" fill="rgba(255,255,255,0.16)"/>
                    <rect x="4"    y="18" width="24" height="14" rx="2.5" fill="rgba(255,255,255,0.14)"/>
                    <rect x="4"    y="34" width="40" height="10" rx="2.5" fill="rgba(255,255,255,0.10)"/>
                </svg>
                <!-- Центральная иконка -->
                <div class="absolute inset-0 flex items-center justify-center">
                    <Images size={20} class="text-white drop-shadow-md" strokeWidth={2.2} />
                </div>
            </div>
            <!-- Sparkle-бейдж -->
            <div class="absolute -bottom-1 -right-1 w-[18px] h-[18px] rounded-full
                        bg-[#0f0f0f] flex items-center justify-center
                        ring-1 ring-fuchsia-400/50">
                <Sparkles size={9} class="text-fuchsia-400" strokeWidth={2.5} fill="currentColor" />
            </div>
        </div>
    {:else}
        <!-- 💬 TEXT CHAT — аватар провайдера + нейтральный shadow для pop -->
        <div class="w-12 h-12 rounded-2xl flex items-center justify-center flex-shrink-0
                    shadow-md shadow-black/25 ring-1 ring-white/10
                    {aiModel?.color || 'bg-slate-600'}">
            {#if aiModel}
                <Icons provider={aiModel.provider} size={24} />
            {:else}
                <!-- Если данные еще не пришли из сокета, покажется красивый лоадер -->
                <div class="w-6 h-6 rounded-full bg-slate-500 animate-pulse">
                </div>
            {/if}
        </div>
    {/if}

    <!-- Текстовый блок (Название и последнее сообщение) -->
    <div class="flex-1 min-w-0">
        <div class="flex justify-between items-baseline mb-1">
            <p class="text-sm font-extralight text-white truncate pr-2">
                {chat.title}
            </p>
            <span class="text-[10px] text-gray-500 font-medium whitespace-nowrap">
                {chat.id}
            </span>
        </div>
        {#if isImageSession}
            <!-- 🖼️ Image session: last_message не нужен — показываем метку -->
            <p class="text-xs text-purple-300/70 truncate pr-4 flex items-center gap-1">
                <Sparkles size={10} class="text-fuchsia-400 flex-shrink-0" strokeWidth={2.5} />
                <span>Image session</span>
            </p>
        {:else}
            <p class="text-xs text-gray-400 truncate pr-4">
                {chat.last_message || "Нет сообщений"}
            </p>
        {/if}
    </div>

    <!-- Правый блок: Статус закреплен или нет -->
    {#if chat.is_pinned}
        <div class="absolute top-0 right-2 text-[#2481cc] text-sm">
            📌
        </div>
    {/if}

    <!-- Правый блок: Статус и счетчик непрочитанных -->
    <div class="absolute bottom-2 right-2 min-w-[20px]">
        {#if chat.status === 'unread' && chat.unread_count > 0}
            <span class="bg-[#2481cc] text-white text-[10px] font-bold rounded-full h-4.5 min-w-[18px] flex items-center
            justify-center px-1 animate-pulse"
            >
                {chat.unread_count}
            </span>
        {:else}
            <!-- Иконка двойной галочки, если прочитано -->
            <span class="text-[#2481cc] opacity-80">
                <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M5 13l4 4L19 7M5 13l4 4L19 7" />
                </svg>
            </span>
        {/if}
    </div>
</div>

<style>
    .chat {
        user-select: none;
        -webkit-user-select: none;
        touch-action: pan-y;
        -webkit-touch-callout: none;
    }

    /* 🖼️ IMAGE SESSION — микро-паттерн "фото-рамки" в правой части ряда */
    .chat-image-session::before {
        content: '';
        position: absolute;
        inset: 0;
        border-radius: inherit;
        pointer-events: none;
        background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='80' height='80' viewBox='0 0 80 80'%3E%3Crect x='4' y='8' width='28' height='22' rx='4' fill='%23d946ef' fill-opacity='0.5'/%3E%3Crect x='38' y='4' width='22' height='16' rx='4' fill='%23a855f7' fill-opacity='0.4'/%3E%3Crect x='14' y='38' width='24' height='30' rx='4' fill='%23c026d3' fill-opacity='0.45'/%3E%3Crect x='46' y='28' width='30' height='24' rx='4' fill='%238b5cf6' fill-opacity='0.35'/%3E%3C/svg%3E");
        background-size: 160px 160px;
        background-repeat: repeat;
        opacity: 0.04;
        mask: linear-gradient(to right, transparent 40%, black 85%);
        -webkit-mask: linear-gradient(to right, transparent 40%, black 85%);
    }

    /* 💬 TEXT CHAT — микро-паттерн "пузыри сообщений" в правой части ряда */
    .chat-text-session::before {
        content: '';
        position: absolute;
        inset: 0;
        border-radius: inherit;
        pointer-events: none;
        background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='80' height='80' viewBox='0 0 80 80'%3E%3Cpath d='M10 10 h28 a4 4 0 0 1 4 4 v12 a4 4 0 0 1 -4 4 h-20 l-7 5 v-5 a4 4 0 0 1 -5 -4 v-12 a4 4 0 0 1 4 -4z' fill='%230ea5e9' fill-opacity='0.5'/%3E%3Cpath d='M48 42 h24 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-16 l-6 5 v-5 a4 4 0 0 1 -2 -4 v-10 a4 4 0 0 1 4 -4z' fill='%2338bdf8' fill-opacity='0.4'/%3E%3C/svg%3E");
        background-size: 160px 160px;
        background-repeat: repeat;
        opacity: 0.04;
        mask: linear-gradient(to right, transparent 40%, black 85%);
        -webkit-mask: linear-gradient(to right, transparent 40%, black 85%);
    }
</style>