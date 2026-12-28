<script lang="ts">
    import { createEventDispatcher } from 'svelte';
    import type { ComponentType } from 'svelte';
    import { MessageCircleMore, Lightbulb, Settings, ChevronRight, Bot } from 'lucide-svelte';
    import WebApp from '@twa-dev/sdk';
    import robotWebp from '../../assets/welcome_bot.webp';

    export let brandName = 'Your Brand';

    type MenuAction = 'start_chat' | 'explore' | 'customize';

    const dispatch = createEventDispatcher<{ action: MenuAction }>();

    const menuItems: { id: MenuAction; label: string; icon: ComponentType; iconClass: string }[] = [
        { id: 'start_chat', label: 'Start Chatting',    icon: MessageCircleMore, iconClass: 'text-cyan-300' },
        { id: 'explore',    label: 'Explore Features',  icon: Lightbulb,         iconClass: 'text-yellow-300' },
        { id: 'customize',  label: 'Customize Your AI', icon: Settings,          iconClass: 'text-cyan-300' },
    ];

    const star = 'M12 0C12.9 6.6 17.4 11.1 24 12C17.4 12.9 12.9 17.4 12 24C11.1 17.4 6.6 12.9 0 12C6.6 11.1 11.1 6.6 12 0Z';

    let robotBroken = false;

    function handleAction(id: MenuAction) {
        WebApp.HapticFeedback?.impactOccurred('light');
        dispatch('action', id); // заглушка — обработчик в App.svelte
    }
</script>

<div class="welcome-bg relative flex flex-col h-full w-full rounded-[48px] border border-tg-border shadow-2xl overflow-hidden font-sans">

    <!-- Декор -->
    <div class="dots absolute top-0 left-0 w-32 h-32 pointer-events-none"></div>
    <div class="ring-glow absolute -top-10 -right-10 w-32 h-32 rounded-full border-2 border-cyan-400/50 pointer-events-none"></div>

    <!-- ЗАГОЛОВОК -->
    <header class="relative z-10 shrink-0 px-3 pt-3 text-center select-none">
        <div class="flex items-center justify-center gap-8 mb-2">
            {#each [7, 10, 7, 10] as s}
                <svg width={s} height={s} viewBox="0 0 24 24" fill="currentColor" class="text-indigo-300/90"><path d={star}/></svg>
            {/each}
        </div>
        <h1 class="text-white text-xl font-bold tracking-[0.4em] pl-[0.4em]">WELCOME</h1>
        <div class="mt-2 flex items-center justify-center gap-2.5">
            <span class="h-0.5 w-8 rounded-full bg-indigo-400 shrink-0"></span>
            <p class="text-slate-200 text-xs">Your AI companion, ready to help.</p>
            <span class="h-0.5 w-8 rounded-full bg-indigo-400 shrink-0"></span>
        </div>
    </header>

    <!-- СКРОЛЛ-ЗОНА -->
    <div class="relative z-10 flex-1 overflow-y-auto overscroll-contain [scrollbar-width:none] [&::-webkit-scrollbar]:hidden px-3 pb-24">
        <div class="flex flex-col min-h-full">

            <!-- РОБОТ -->
            <div class="relative flex-1 min-h-[150px] mt-1">
                <div class="bubble absolute top-2 right-0 z-20 px-4 pt-2.5 pb-6 rounded-2xl">
                    <p class="text-white font-bold text-base leading-tight">Ask me<br/>anything!</p>
                    <svg width="10" height="10" viewBox="0 0 24 24" fill="currentColor" class="text-purple-300 absolute left-3 bottom-2"><path d={star}/></svg>
                    <svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" class="text-purple-300 absolute right-3 bottom-1.5"><path d={star}/></svg>
                </div>

                {#if !robotBroken}
                    <img
                            src={robotWebp}
                            on:error={() => robotBroken = true}
                            alt="AI assistant"
                            class="absolute bottom-0 left-1/2 -translate-x-1/2 z-10 h-full w-auto max-w-[62%] object-contain object-bottom pointer-events-none select-none drop-shadow-[0_16px_32px_rgba(0,0,0,0.35)]"
                    />
                {:else}
                    <div class="absolute bottom-2 left-1/2 -translate-x-1/2 w-28 h-28 rounded-full bg-white/10 border border-white/20 backdrop-blur-xl flex items-center justify-center">
                        <Bot size={56} strokeWidth={1.5} class="text-cyan-200" />
                    </div>
                {/if}
            </div>

            <!-- МЕНЮ: 56px -->
            <nav class="relative z-20 shrink-0 space-y-2.5 mt-3">
                {#each menuItems as item (item.id)}
                    <button
                            on:click={() => handleAction(item.id)}
                            class="w-full h-14 px-3 flex items-center gap-3 rounded-2xl
                                   bg-[#0c1a2c]/85 backdrop-blur-xl border border-white/10
                                   shadow-lg shadow-black/25 transition-transform duration-200 active:scale-[0.97]"
                    >
                        <span class="w-10 h-10 shrink-0 rounded-full border border-white/15 bg-white/5 flex items-center justify-center {item.iconClass}">
                            <svelte:component this={item.icon} size={20} strokeWidth={2} />
                        </span>
                        <span class="flex-1 text-left text-white text-[15px] font-semibold">{item.label}</span>
                        <ChevronRight size={20} strokeWidth={2.5} class="text-cyan-300 shrink-0" />
                    </button>
                {/each}
            </nav>

            <!-- БРЕНДИНГ -->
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
                <p class="text-[11px] font-medium text-slate-600">Powered by {brandName}</p>
            </footer>
        </div>
    </div>
</div>

<style>
    .welcome-bg {
        background:
                radial-gradient(85% 60% at 40% 58%, rgba(56, 189, 248, 0.45) 0%, rgba(13, 148, 136, 0.28) 45%, rgba(13, 148, 136, 0) 72%),
                linear-gradient(180deg, #04070f 0%, #071c2e 34%, #14506b 56%, #7fb0c6 76%, #c9cdf6 100%);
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

    .bubble {
        background: #062230;
        border: 2px solid #22d3ee;
        box-shadow: 0 0 18px rgba(34, 211, 238, 0.5), inset 0 0 16px rgba(34, 211, 238, 0.18);
    }
    .bubble::after {
        content: '';
        position: absolute;
        left: 18px;
        bottom: -8px;
        width: 14px;
        height: 14px;
        background: #062230;
        border-left: 2px solid #22d3ee;
        border-bottom: 2px solid #22d3ee;
        border-bottom-left-radius: 4px;
        transform: rotate(-45deg);
    }
</style>