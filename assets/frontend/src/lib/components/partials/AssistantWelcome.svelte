<script lang="ts">
    import { createEventDispatcher } from 'svelte';
    import { Bot, MessageCirclePlus, Images } from 'lucide-svelte';
    import WebApp from '@twa-dev/sdk';
    import robotWebp from '../../../assets/welcome_bot.webp';
    import { dict } from '../../i18n/dict';
    import { lang } from '../../../stores/multilanguage';

    export let brandName = 'IntelljBot';

    const dispatch = createEventDispatcher();

    const star = 'M12 0C12.9 6.6 17.4 11.1 24 12C17.4 12.9 12.9 17.4 12 24C11.1 17.4 6.6 12.9 0 12C6.6 11.1 11.1 6.6 12 0Z';

    let robotBroken = false;

    const quickActions = [
        { id: 'chat', label: dict[$lang].start_chat, icon: MessageCirclePlus, iconClass: 'text-tg-link' },
        { id: 'image', label: dict[$lang].generate_image, icon: Images, iconClass: 'text-purple-400' },
    ];

    function handleAction(id: string) {
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('light');
        dispatch('select', id);
    }
</script>

<!-- Контейнер на весь экран, без скролла -->
<div class="relative flex flex-col items-center justify-end h-full w-full pb-24">

    <!-- РОБОТ: absolute, на весь экран, позади кнопок -->
    <div class="absolute inset-0 flex items-center justify-center pointer-events-none">
        {#if !robotBroken}
            <img
                    src={robotWebp}
                    on:error={() => robotBroken = true}
                    alt="AI assistant"
                    class="h-[85%] w-auto object-contain drop-shadow-[0_16px_32px_rgba(0,0,0,0.35)]"
            />
        {:else}
            <div class="w-40 h-40 rounded-full bg-white/10 border border-white/20 backdrop-blur-xl flex items-center justify-center">
                <Bot size={80} strokeWidth={1.5} class="text-cyan-200" />
            </div>
        {/if}
    </div>

    <!-- Баббл робота: привязан к голове, но в верхней трети экрана -->
    <div class="absolute top-[20%] right-[5%] z-[1] pointer-events-none select-none
            max-w-[160px] rounded-[20px] rounded-bl-[6px] bg-tg-secondary-bg
            border-2 border-cyan-400 p-3 shadow-[0_0_15px_rgba(34,211,238,0.3)]">
        <p class="text-tg-text font-semibold text-[13px] leading-tight">
            {dict[$lang].ask_anything}
        </p>
        <svg width="10" height="10" viewBox="0 0 24 24" fill="currentColor" class="text-purple-300 absolute left-2 bottom-1.5"><path d={star}/></svg>
        <svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor" class="text-purple-300 absolute right-2 bottom-1"><path d={star}/></svg>
    </div>

    <!-- КНОПКИ: внизу, поверх робота -->
    <div class="relative z-10 w-full max-w-xs space-y-2.5 px-4">
        {#each quickActions as item (item.id)}
            <button on:click={() => handleAction(item.id)}
                    class="w-full h-14 px-4 flex items-center gap-3 rounded-2xl bg-tg-button/20 backdrop-blur-xl
                     border border-tg-button shadow-lg select-none transition-transform duration-150 active:scale-95"
            >
                <span class="w-10 h-10 shrink-0 rounded-full border border-tg-button/15 bg-tg-card flex items-center justify-center {item.iconClass}">
                    <svelte:component this={item.icon} size={20} strokeWidth={2} />
                </span>
                <span class="flex-1 text-left text-tg-text text-[15px] font-semibold">{item.label}</span>
            </button>
        {/each}
    </div>

    <!-- Бренд -->
    <footer class="relative z-10 mt-4 flex flex-col items-center gap-1.5 select-none">
        <div class="w-full flex items-center gap-3">
            <span class="flex-1 h-px bg-slate-500/40"></span>
            <svg width="24" height="21" viewBox="0 0 30 26">
                <defs>
                    <linearGradient id="welcomeBrandGrad2" x1="0" y1="0" x2="1" y2="1">
                        <stop offset="0" stop-color="#38bdf8"/>
                        <stop offset="1" stop-color="#a855f7"/>
                    </linearGradient>
                </defs>
                <path fill-rule="evenodd" d="M15 0 30 26H0Z M15 11 21.5 22.5H8.5Z" fill="url(#welcomeBrandGrad2)"/>
            </svg>
            <span class="flex-1 h-px bg-slate-500/40"></span>
        </div>
        <p class="text-[11px] font-medium text-tg-hint">Powered by {brandName}</p>
    </footer>
</div>