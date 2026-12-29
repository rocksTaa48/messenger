<script lang="ts">
    import { createEventDispatcher } from 'svelte';
    import type { ComponentType } from 'svelte';
    import {Images, Lightbulb, ChevronRight, Bot, MessageCirclePlusIcon} from 'lucide-svelte';
    import WebApp from '@twa-dev/sdk';
    import robotWebp from '../../assets/welcome_bot.webp';
    import { dict } from '../i18n/dict';
    import { lang } from '../../stores/multilanguage';


    export let brandName = 'IntelljBot';

    type MenuAction = 'start_chat' | 'explore' | 'start_image_sesson' | 'settings';

    const dispatch = createEventDispatcher();

    const menuItems: { id: MenuAction; label: string; icon: ComponentType; iconClass: string }[] =
        [
            {
                id: 'CreateChat',
                label: dict[$lang].start_chat,
                icon: MessageCirclePlusIcon,
                iconClass: 'text-tg-text'
            },
            {
                id: 'CreateImageSession',
                label: dict[$lang].generate_image,
                icon: Images,
                iconClass: 'text-tg-text'
            },
            {
                id: 'Metadata',
                label: dict[$lang].explore,
                icon: Lightbulb,
                iconClass: 'text-yellow-300'
            },
        ];

    const star = 'M12 0C12.9 6.6 17.4 11.1 24 12C17.4 12.9 12.9 17.4 12 24C11.1 17.4 6.6 12.9 0 12C6.6 11.1 11.1 6.6 12 0Z';

    let robotBroken = false;

    function handleAction(id) {
        WebApp.HapticFeedback?.impactOccurred('light');
        dispatch('change', id);
    }
</script>

<div class="welcome-bg relative flex flex-col h-full w-full rounded-[48px] border border-tg-border shadow-2xl overflow-hidden font-sans">

    <!-- ЗАДНИЙ ПЛАН -->
    <div class="dots absolute top-0 left-0 w-32 h-32 pointer-events-none"></div>
    <div class="ring-glow absolute -top-10 -right-10 w-32 h-32 rounded-full border-2 border-cyan-400/50 pointer-events-none"></div>

    <!-- РОБОТ -->
    {#if !robotBroken}
        <img
                src={robotWebp}
                on:error={() => robotBroken = true}
                alt="AI assistant"
                class="robot-layer absolute left-1/2 -translate-x-1/2 z-0 w-auto max-w-none object-contain object-top pointer-events-none select-none drop-shadow-[0_16px_32px_rgba(0,0,0,0.35)]"
        />
    {:else}
        <div class="absolute top-[22%] left-1/2 -translate-x-1/2 z-0 w-36 h-36 rounded-full bg-white/10 border border-white/20 backdrop-blur-xl flex items-center justify-center pointer-events-none">
            <Bot size={72} strokeWidth={1.5} class="text-cyan-200" />
        </div>
    {/if}

    <!-- Реплика привязана роботу -->
    <div class="absolute top-[20%] left-[58%] z-[1] pointer-events-none select-none
            max-w-[180px] rounded-[20px] rounded-bl-[6px] bg-[var(--color-tg-secondary-bg)]
            border-2 border-cyan-400 p-4 shadow-[0_0_15px_rgba(34,211,238,0.3)]">
        <p class="text-[var(--color-tg-text)] font-semibold text-[15px] leading-tight">
            {dict[$lang].ask_anything}
        </p>

        <svg width="10" height="10" viewBox="0 0 24 24" fill="currentColor" class="text-purple-300 absolute left-3 bottom-2"><path d={star}/></svg>
        <svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" class="text-purple-300 absolute right-3 bottom-1.5"><path d={star}/></svg>
    </div>

    <!-- ПЕРЕДНИЙ ПЛАН -->
    <header class="relative z-10 shrink-0 px-3 pt-3 text-center select-none">
        <div class="flex items-center justify-center gap-8 mb-2">
            {#each [7, 10, 7, 10] as s}
                <svg width={s} height={s} viewBox="0 0 24 24" fill="currentColor" class="text-indigo-300/90"><path d={star}/></svg>
            {/each}
        </div>
        <h1 class="text-tg-text text-xl font-bold tracking-wider pl-2">
            {dict[$lang].hello}
        </h1>
        <div class="mt-2 flex items-center justify-center gap-2.5">
            <span class="h-0.5 w-8 rounded-full bg-indigo-400 shrink-0"></span>
            <p class="text-tg-hint text-xs">
                {dict[$lang].ready_to_help}
            </p>
            <span class="h-0.5 w-8 rounded-full bg-indigo-400 shrink-0"></span>
        </div>
    </header>

    <div class="relative z-10 flex-1 overflow-y-auto overscroll-contain [scrollbar-width:none] [&::-webkit-scrollbar]:hidden px-3 pb-24">
        <div class="flex flex-col min-h-full">

            <!-- Пустое "окно" просто пропускаем фон с роботом, кнопки прижаты книзу -->
            <div class="flex-1 min-h-[150px]"></div>

            <!-- МЕНЮ: поверх робота, слегка просвечивает -->
            <nav class="relative shrink-0 space-y-2.5">
                {#each menuItems as item (item.id)}
                    <button on:click={() => handleAction(item.id)}
                            on:touchstart={() => {}}
                            class="w-full h-14 px-3 flex items-center gap-3 rounded-2xl bg-tg-button/20 backdrop-blur-xl
                             border border-tg-button shadow-2xl shadow-tg-card transform-gpu touch-manipulation
                             select-none transition-transform duration-150 active:scale-95"
                    >
                        <span class="w-10 h-10 shrink-0 rounded-full border border-tg-button/15 bg-tg-card flex items-center justify-center {item.iconClass}">
                            <svelte:component this={item.icon} size={20} strokeWidth={2} />
                        </span>
                        <span class="flex-1 text-left text-tg-text text-[15px] font-semibold">{item.label}</span>
                        <ChevronRight size={20} strokeWidth={2.5} class="text-tg-text shrink-0" />
                    </button>
                {/each}
            </nav>

            <footer class="shrink-0 mt-4 flex flex-col items-center gap-1.5 select-none">
                <div class="w-full flex items-center gap-3">
                    <span class="flex-1 h-px bg-slate-500/40"></span>
                    <svg width="24" height="21" viewBox="0 0 30 26">
                        <defs>
                            <linearGradient id="welcomeBrandGrad" x1="0" y1="0" x2="1" y2="1">
                                <stop offset="0" stop-color="#38bdf8"/>
                                <stop offset="1" stop-color="#a855f7"/>
                            </linearGradient>
                        </defs>
                        <path fill-rule="evenodd" d="M15 0 30 26H0Z M15 11 21.5 22.5H8.5Z" fill="url(#welcomeBrandGrad)"/>
                    </svg>
                    <span class="flex-1 h-px bg-slate-500/40"></span>
                </div>
                <p class="text-[11px] font-medium text-tg-hint">Powered by {brandName}</p>
            </footer>
        </div>
    </div>
</div>

<style>
    .welcome-bg {
        background:
            /* Мягкое акцентное свечение в центре (аналог rgba(56, 189, 248, 0.45)) */
                radial-gradient(
                        85% 60% at 40% 58%,
                        color-mix(in srgb, var(--color-tg-button) 45%, transparent) 0%,
                        color-mix(in srgb, var(--color-tg-link) 25%, transparent) 45%,
                        transparent 72%
                ),
                    /* Основной вертикальный градиент от фона к мягкому акценту и вторичному фону */
                linear-gradient(
                        180deg,
                        var(--color-tg-bg) 0%,
                        color-mix(in srgb, var(--color-tg-bg) 82%, var(--color-tg-button)) 34%,
                        color-mix(in srgb, var(--color-tg-bg) 52%, var(--color-tg-button)) 56%,
                        color-mix(in srgb, var(--color-tg-secondary-bg) 65%, var(--color-tg-button)) 76%,
                        var(--color-tg-secondary-bg) 100%
                );
    }

    /* Крутилки робота: позиция головы и размер относительно окна */
    .robot-layer {
        top: var(--robot-top, 14%);
        height: var(--robot-height, 62%);
    }

    .dots {
        background-image: radial-gradient(rgba(94, 234, 212, 0.4) 1px, transparent 1.4px);
        background-size: 14px 14px;
        -webkit-mask-image: radial-gradient(closest-side at 0 0, #000 55%, transparent 100%);
        mask-image: radial-gradient(closest-side at 0 0, #000 55%, transparent 100%);
    }

    .ring-glow {
        box-shadow: 0 0 24px rgba(34, 211, 238, 0.35), inset 0 0 24px rgba(34, 211, 238, 0.2);
    }
</style>