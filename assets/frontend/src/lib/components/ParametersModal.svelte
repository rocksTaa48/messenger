<script lang="ts">
    import { slide, fade } from 'svelte/transition';
    import { X, Settings2, RotateCcw } from 'lucide-svelte';
    import { createEventDispatcher } from 'svelte';
    import WebApp from "@twa-dev/sdk";

    export let isOpen = false;

    // Пропы для инициализации текущих сохраненных значений
    export let initialTemperature = 0.65;
    export let initialTopP = 0.9;
    export let initialFrequencyPenalty = 0.15;
    export let initialPresencePenalty = 0.1;

    // ЖЕСТКИЕ ЗАВОДСКИЕ ДЕФОЛТЫ
    const DEFAULT_TEMPERATURE = 0.75;
    const DEFAULT_TOP_P = 0.9;
    const DEFAULT_FREQUENCY_PENALTY = 0.15;
    const DEFAULT_PRESENCE_PENALTY = 0.1;

    const TEMP_MIN = 0.0;
    const TEMP_MAX = 1.2;
    const TOP_P_MIN = 0.1;
    const TOP_P_MAX = 1.0;
    const PENALTY_MIN = 0.0;
    const PENALTY_MAX = 1.0;

    function clamp(v: number, min: number, max: number): number {
        if (!Number.isFinite(v)) return min;
        return Math.max(min, Math.min(max, v));
    }

    const dispatch = createEventDispatcher<{
        apply: { temperature: number; topP: number; frequencyPenalty: number; presencePenalty: number };
        close: void;
    }>();

    let temperature = initialTemperature;
    let topP = initialTopP;
    let frequencyPenalty = initialFrequencyPenalty;
    let presencePenalty = initialPresencePenalty;

    // При открытии модалки берем значения из БД (через пропы) и клампим их
    $: if (isOpen) {
        temperature = clamp(initialTemperature, TEMP_MIN, TEMP_MAX);
        topP = clamp(initialTopP, TOP_P_MIN, TOP_P_MAX);
        frequencyPenalty = clamp(initialFrequencyPenalty, PENALTY_MIN, PENALTY_MAX);
        presencePenalty = clamp(initialPresencePenalty, PENALTY_MIN, PENALTY_MAX);
    }

    function close() {
        dispatch('close');
    }

    function resetToDefaults() {
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('light');
        // Присваиваем жесткие константы, игнорируя пропы
        temperature = DEFAULT_TEMPERATURE;
        topP = DEFAULT_TOP_P;
        frequencyPenalty = DEFAULT_FREQUENCY_PENALTY;
        presencePenalty = DEFAULT_PRESENCE_PENALTY;
    }

    function handleApply() {
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('medium');
        dispatch('apply', {
            temperature: clamp(temperature, TEMP_MIN, TEMP_MAX),
            topP: clamp(topP, TOP_P_MIN, TOP_P_MAX),
            frequencyPenalty: clamp(frequencyPenalty, PENALTY_MIN, PENALTY_MAX),
            presencePenalty: clamp(presencePenalty, PENALTY_MIN, PENALTY_MAX),
        });
    }

    function triggerHaptic() {
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('light');
    }
</script>

<svelte:body class:overflow-hidden={isOpen} class:touch-none={isOpen} />

{#if isOpen}
    <div class="fixed inset-0 z-[110] flex items-center justify-center p-5 pointer-events-auto">
        <div
                on:click={close}
                class="absolute inset-0 bg-black/60 backdrop-blur-sm"
                transition:fade={{ duration: 150 }}
        ></div>

        <div
                class="relative z-10 w-full bg-tg-bg border border-tg-border rounded-[28px] shadow-2xl flex flex-col overflow-hidden overscroll-none"
                style="max-height: 75dvh;"
                transition:slide={{ y: 200, duration: 250 }}
        >
            <div class="flex justify-between items-center px-5 pt-5 pb-3 flex-shrink-0">
                <div class="min-w-0">
                    <h3 class="text-lg font-bold text-tg-text flex items-center gap-2">
                        <Settings2 size={18} class="text-tg-link" />
                        Параметры генерации
                    </h3>
                    <p class="text-xs text-tg-hint mt-0.5">Настройте поведение модели</p>
                </div>
                <button
                        on:click={() => { close(); triggerHaptic(); }}
                        class="p-2 bg-tg-card rounded-full text-tg-hint hover:text-tg-text transition-colors active:scale-95 flex-shrink-0 ml-3"
                >
                    <X size={18} />
                </button>
            </div>

            <div class="h-px bg-tg-border mx-5"></div>

            <div class="flex-1 min-h-0 overflow-y-auto scrollbar-none px-5 py-4 space-y-5" style="-webkit-overflow-scrolling: touch;">
                <!-- Temperature -->
                <div class="space-y-2">
                    <div class="flex justify-between items-center">
                        <label class="text-sm font-medium text-tg-text">Креативность</label>
                        <span class="text-sm font-mono font-bold text-tg-link bg-tg-link/10 px-2 py-0.5 rounded-md">{temperature.toFixed(2)}</span>
                    </div>
                    <input type="range" min={TEMP_MIN} max={TEMP_MAX} step="0.05" bind:value={temperature} class="w-full h-2 bg-tg-card rounded-lg appearance-none cursor-pointer slider-thumb" />
                    <div class="flex justify-between text-[10px] text-tg-hint px-0.5">
                        <span>Точнее</span>
                        <span>Креативнее</span>
                    </div>
                </div>

                <!-- Top P -->
                <div class="space-y-2">
                    <div class="flex justify-between items-center">
                        <label class="text-sm font-medium text-tg-text">Разнообразие словаря</label>
                        <span class="text-sm font-mono font-bold text-tg-link bg-tg-link/10 px-2 py-0.5 rounded-md">{topP.toFixed(2)}</span>
                    </div>
                    <input type="range" min={TOP_P_MIN} max={TOP_P_MAX} step="0.05" bind:value={topP} class="w-full h-2 bg-tg-card rounded-lg appearance-none cursor-pointer slider-thumb" />
                    <div class="flex justify-between text-[10px] text-tg-hint px-0.5">
                        <span>Узкий выбор</span>
                        <span>Широкий выбор</span>
                    </div>
                </div>

                <!-- Frequency Penalty -->
                <div class="space-y-2">
                    <div class="flex justify-between items-center">
                        <label class="text-sm font-medium text-tg-text">Штраф за повтор слов</label>
                        <span class="text-sm font-mono font-bold text-tg-link bg-tg-link/10 px-2 py-0.5 rounded-md">{frequencyPenalty.toFixed(2)}</span>
                    </div>
                    <input type="range" min={PENALTY_MIN} max={PENALTY_MAX} step="0.05" bind:value={frequencyPenalty} class="w-full h-2 bg-tg-card rounded-lg appearance-none cursor-pointer slider-thumb" />
                    <div class="flex justify-between text-[10px] text-tg-hint px-0.5">
                        <span>Без штрафа</span>
                        <span>Сильный штраф</span>
                    </div>
                </div>

                <!-- Presence Penalty -->
                <div class="space-y-2">
                    <div class="flex justify-between items-center">
                        <label class="text-sm font-medium text-tg-text">Штраф за повтор тем</label>
                        <span class="text-sm font-mono font-bold text-tg-link bg-tg-link/10 px-2 py-0.5 rounded-md">{presencePenalty.toFixed(2)}</span>
                    </div>
                    <input type="range" min={PENALTY_MIN} max={PENALTY_MAX} step="0.05" bind:value={presencePenalty} class="w-full h-2 bg-tg-card rounded-lg appearance-none cursor-pointer slider-thumb" />
                    <div class="flex justify-between text-[10px] text-tg-hint px-0.5">
                        <span>Без штрафа</span>
                        <span>Сильный штраф</span>
                    </div>
                </div>
            </div>

            <div class="h-px bg-tg-border mx-5"></div>

            <!-- КНОПКИ -->
            <div class="px-5 pb-5 pt-4 flex-shrink-0 flex gap-3">
                <button
                        on:click={resetToDefaults}
                        class="flex-1 bg-tg-card text-tg-destructive font-semibold py-3.5 rounded-2xl flex items-center justify-center gap-2 active:scale-[0.98] transition-all border border-tg-border hover:bg-tg-card-hover"
                >
                    <RotateCcw size={18} /> Сбросить
                </button>
                <button
                        on:click={handleApply}
                        class="flex-1 bg-tg-button text-tg-button-text font-bold py-3.5 rounded-2xl flex items-center justify-center gap-2 active:scale-[0.98] transition-all shadow-lg shadow-tg-button/20"
                >
                    Применить
                </button>
            </div>
        </div>
    </div>
{/if}

<style>
    .scrollbar-none::-webkit-scrollbar { display: none; }
    .scrollbar-none { -ms-overflow-style: none; scrollbar-width: none; }

    .slider-thumb {
        -webkit-appearance: none;
        appearance: none;
        background: var(--tg-theme-text-color);
        opacity: 0.12;
        border-radius: 999px;
        height: 6px;
    }

    .slider-thumb::-webkit-slider-thumb {
        -webkit-appearance: none;
        appearance: none;
        width: 22px;
        height: 22px;
        border-radius: 50%;
        background: var(--tg-theme-link-color);
        cursor: pointer;
        border: 3px solid var(--tg-theme-bg-color);
        box-shadow: 0 2px 8px color-mix(in srgb, var(--tg-theme-link-color) 50%, transparent);
    }

    .slider-thumb::-moz-range-thumb {
        width: 22px;
        height: 22px;
        border-radius: 50%;
        background: var(--tg-theme-link-color);
        cursor: pointer;
        border: 3px solid var(--tg-theme-bg-color);
        box-shadow: 0 2px 8px color-mix(in srgb, var(--tg-theme-link-color) 50%, transparent);
    }

    .slider-thumb::-moz-range-track {
        background: var(--tg-theme-text-color);
        opacity: 0.12;
        border-radius: 999px;
        height: 6px;
    }
</style>