<script lang="ts">
    import { fly } from 'svelte/transition';
    import { dismissedHints } from '../../../stores/hintsStore';

    export let id: string;
    export let after: string | null = null; // ID тоста, после закрытия которого нужно показаться
    export let title: string = '';
    export let text: string;
    export let accentColor: 'indigo' | 'emerald' | 'rose' | 'amber' = 'indigo';
    export let position: 'top' | 'bottom' = 'top';

    let readyToShow = !after; // Если зависимости нет — готовы сразу
    let delayTimer: ReturnType<typeof setTimeout>;

    // Следим за закрытием предыдущей подсказки
    $: if (after) {
        if ($dismissedHints[after]) {
            // Даём 300мс на завершение анимации исчезновения первого
            delayTimer = setTimeout(() => {
                readyToShow = true;
            }, 300);
        } else {
            readyToShow = false;
            clearTimeout(delayTimer);
        }
    }

    // Показываем только если: этот тост ещё не закрыт и предыдущий если таковой был уже закрыт
    $: isVisible = !$dismissedHints[id] && readyToShow;

    function closeHint() {
        dismissedHints.dismiss(id);
    }

    const glowStyles = {
        indigo: 'from-indigo-500/20 via-transparent to-transparent',
        emerald: 'from-emerald-500/20 via-transparent to-transparent',
        rose: 'from-rose-500/20 via-transparent to-transparent',
        amber: 'from-amber-500/20 via-transparent to-transparent'
    };

    // Классы позиционирования поверх интерфейса
    const positionStyles = {
        top: 'top-16 left-3 right-3',
        bottom: 'bottom-24 left-3 right-3'
    };

    // Виброотклик
    function triggerHaptic() {
        const tg = (window as any).Telegram?.WebApp;
        if (tg?.HapticFeedback) {
            tg.HapticFeedback.impactOccurred('light');
        }
    }
</script>

{#if isVisible}
    <div
            transition:fly={{ y: position === 'top' ? -20 : 20, duration: 250 }}
            class="fixed {positionStyles[position]} z-50 mx-auto max-w-md overflow-hidden rounded-2xl bg-tg-card border border-tg-border p-4 shadow-2xl backdrop-blur-md"
    >
        <div
                class="pointer-events-none absolute inset-0 bg-gradient-to-r {glowStyles[accentColor]}"
        ></div>

        <div class="relative flex items-start justify-between gap-3">
            <div class="flex items-start gap-3">
                {#if $$slots.icon}
                    <div class="mt-0.5 shrink-0">
                        <slot name="icon" />
                    </div>
                {/if}

                <div class="flex flex-col gap-1">
                    {#if title}
                        <h4 class="text-sm font-semibold text-tg-text leading-tight">
                            {title}
                        </h4>
                    {/if}
                    <p class="text-xs text-tg-text/50 leading-relaxed">
                        {text}
                    </p>
                </div>
            </div>

            <!-- Кнопка закрытия -->
            <button on:click={() => {
                        closeHint();
                        triggerHaptic();
                    }}
                    aria-label="Закрыть подсказку"
                    class="shrink-0 rounded-full p-1 text-tg-text bg-tg-card-hover hover:text-tg-link
                     transition active:scale-90"
            >
                <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                    <path stroke-linecap="round" stroke-linejoin="round" d="M6 18L18 6M6 6l12 12" />
                </svg>
            </button>
        </div>
    </div>
{/if}
