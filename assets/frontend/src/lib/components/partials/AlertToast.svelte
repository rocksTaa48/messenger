<script lang="ts">
    import { onDestroy } from 'svelte';
    import { fly } from 'svelte/transition';

    export let show: boolean = false;
    export let title: string = '';
    export let text: string = '';
    export let accentColor: 'indigo' | 'emerald' | 'rose' | 'amber' = 'amber';
    export let position: 'top' | 'bottom' = 'top';
    // Время жизни в миллисекундах (если null то висит вечно, пока show === true)
    export let ttl: number | null = null;

    let timer: ReturnType<typeof setTimeout>;

    // Следим за изменением show и запускаем таймер, если задан ttl
    $: {
        clearTimeout(timer);
        if (show && ttl && ttl > 0) {
            timer = setTimeout(() => {
                show = false;
            }, ttl);
        }
    }

    onDestroy(() => {
        clearTimeout(timer);
    });

    const glowStyles = {
        indigo: 'from-indigo-500/30 via-transparent to-transparent',
        emerald: 'from-emerald-500/30 via-transparent to-transparent',
        rose: 'from-rose-500/30 via-transparent to-transparent',
        amber: 'from-amber-500/30 via-transparent to-transparent'
    };

    // Цвета для полоски прогресс-бара снизу
    const barStyles = {
        indigo: 'bg-indigo-500',
        emerald: 'bg-emerald-500',
        rose: 'bg-rose-500',
        amber: 'bg-amber-500'
    };

    const positionStyles = {
        top: 'top-3 left-3 right-3',
        bottom: 'bottom-20 left-3 right-3'
    };
</script>

{#if show}
    <div
            transition:fly={{ y: position === 'top' ? -20 : 20, duration: 250 }}
            class="fixed {positionStyles[position]} z-50 mx-auto max-w-md overflow-hidden rounded-2xl
             bg-tg-card border border-tg-border p-4 shadow-2xl backdrop-blur-xl"
    >
        <!-- Градиентный блик слева -->
        <div
                class="pointer-events-none absolute inset-0 bg-gradient-to-r {glowStyles[accentColor]}"
        ></div>

        <!-- Контент без крестика закрытия -->
        <div class="relative flex items-start gap-3">
            {#if $$slots.icon}
                <div class="mt-0.5 shrink-0">
                    <slot name="icon" />
                </div>
            {/if}

            <div class="flex flex-col gap-0.5">
                {#if title}
                    <h4 class="text-sm font-semibold text-tg-text leading-tight">
                        {title}
                    </h4>
                {/if}
                {#if text}
                    <p class="text-xs text-tg-hint leading-relaxed">
                        {text}
                    </p>
                {/if}
            </div>
        </div>

        <!--  progress bar по нижней кромке, если задан ttl -->
        {#if ttl && ttl > 0}
            <div class="absolute bottom-0 left-0 right-0 h-[2px] bg-tg-border">
                <div
                        class="h-full {barStyles[accentColor]} origin-left animate-shrink"
                        style="animation-duration: {ttl}ms;"
                ></div>
            </div>
        {/if}
    </div>
{/if}

<style>
    @keyframes shrink {
        from {
            transform: scaleX(1);
        }
        to {
            transform: scaleX(0);
        }
    }

    .animate-shrink {
        animation-name: shrink;
        animation-timing-function: linear;
        animation-fill-mode: forwards;
    }
</style>
