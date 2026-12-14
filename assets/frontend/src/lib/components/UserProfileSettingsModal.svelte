<script lang="ts">
    import { slide, fade } from 'svelte/transition';
    import { X, Settings2, Save, ChevronRight, RotateCcw, Sparkles, Image as ImageIcon } from 'lucide-svelte';
    import { createEventDispatcher } from 'svelte';
    import WebApp from "@twa-dev/sdk";
    import { appState } from "../../stores/socketStore";
    import ConfirmModal from './ConfirmModal.svelte';
    import AiModelSelectorModal from './AiModelSelectorModal.svelte';
    import ParametersModal from './ParametersModal.svelte';

    export let isOpen = false;

    const dispatch = createEventDispatcher<{
        save: any;
        close: void;
    }>();

    // Локальное состояние настроек
    let defaultAiModelId = '';
    let defaultImageAiModelId = '';
    let temperature = 0.7;
    let topP = 1.0;
    let frequencyPenalty = 0.0;
    let presencePenalty = 0.0;

    // Состояния модальных окон
    let showUnsavedWarning = false;
    let isModelSelectorOpen = false;
    let isParametersModalOpen = false;

    // Параметры для модального окна выбора модели
    let selectorTitle = '';
    let selectorModels: any[] = [];
    let selectorSelectedId = '';
    let selectorTarget: 'text' | 'image' = 'text';

    // Снимок начального состояния для отслеживания изменений
    let initialState: any = null;

    // Реактивные зависимости
    $: currentUser = $appState?.user;
    $: aiModels = $appState?.ai_models || [];
    $: userStatus = currentUser?.status || 'free';

    $: textModelName = aiModels.find(m => String(m.id) === String(defaultAiModelId))?.display_name || 'Не выбрано';
    $: imageModelName = aiModels.find(m => String(m.id) === String(defaultImageAiModelId))?.display_name || 'Не выбрано';

    // Инициализация данных при открытии модального окна
    $: if (isOpen && currentUser) {
        const initialDefaultAiModelId = currentUser.default_ai_model_id ||
            (aiModels.find(m => m.type === 'llm' && m.type !== 'embedding')?.id || '');
        const initialDefaultImageAiModelId = currentUser.default_image_ai_model_id ||
            (aiModels.find(m => m.type === 'image' || m.display_name?.toLowerCase().includes('image'))?.id || '');

        const overrides = currentUser.profile_overrides || {};
        const initialTemperature = Number(overrides.temperature ?? 0.7);
        const initialTopP = Number(overrides.top_p ?? 1.0);
        const initialFrequencyPenalty = Number(overrides.frequency_penalty ?? 0.0);
        const initialPresencePenalty = Number(overrides.presence_penalty ?? 0.0);

        defaultAiModelId = initialDefaultAiModelId;
        defaultImageAiModelId = initialDefaultImageAiModelId;
        temperature = initialTemperature;
        topP = initialTopP;
        frequencyPenalty = initialFrequencyPenalty;
        presencePenalty = initialPresencePenalty;

        initialState = {
            defaultAiModelId: initialDefaultAiModelId,
            defaultImageAiModelId: initialDefaultImageAiModelId,
            temperature: initialTemperature,
            topP: initialTopP,
            frequencyPenalty: initialFrequencyPenalty,
            presencePenalty: initialPresencePenalty
        };
    }

    // Сброс состояния при закрытии окна
    $: if (!isOpen) {
        initialState = null;
        showUnsavedWarning = false;
    }

    // Проверка наличия несохраненных изменений
    $: isDirty = !!initialState && (
        defaultAiModelId !== initialState.defaultAiModelId ||
        defaultImageAiModelId !== initialState.defaultImageAiModelId ||
        temperature !== initialState.temperature ||
        topP !== initialState.topP ||
        frequencyPenalty !== initialState.frequencyPenalty ||
        presencePenalty !== initialState.presencePenalty
    );

    // Функции управления интерфейсом
    function triggerHaptic(type: 'light' | 'medium' | 'error' = 'light') {
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred(type);
    }

    function requestClose() {
        if (isDirty) {
            showUnsavedWarning = true;
            triggerHaptic('medium');
        } else {
            dispatch('close');
        }
    }

    function handleForceClose() {
        showUnsavedWarning = false;
        dispatch('close');
    }

    function handleSave() {
        triggerHaptic('medium');
        dispatch('save', {
            default_ai_model_id: defaultAiModelId,
            default_image_ai_model_id: defaultImageAiModelId,
            profile_overrides: {
                temperature,
                top_p: topP,
                frequency_penalty: frequencyPenalty,
                presence_penalty: presencePenalty
            }
        });
        dispatch('close');
    }

    function resetBotSettings() {
        temperature = 0.7;
        topP = 1.0;
        frequencyPenalty = 0.0;
        presencePenalty = 0.0;
        triggerHaptic('light');
    }

    function openModelSelector(target: 'text' | 'image') {
        selectorTarget = target;
        if (target === 'text') {
            selectorTitle = 'Текстовая модель';
            selectorModels = aiModels.filter(m => m.type === 'llm' && m.type !== 'embedding');
            selectorSelectedId = defaultAiModelId;
        } else {
            selectorTitle = 'Модель для изображений';
            selectorModels = aiModels.filter(m =>
                m.type === 'image' ||
                m.display_name?.toLowerCase().includes('image') ||
                m.display_name?.toLowerCase().includes('midjourney')
            );
            selectorSelectedId = defaultImageAiModelId;
        }
        isModelSelectorOpen = true;
        triggerHaptic('light');
    }

    function handleModelSelect(event: CustomEvent<string>) {
        const selectedId = event.detail;
        if (selectorTarget === 'text') {
            defaultAiModelId = selectedId;
        } else {
            defaultImageAiModelId = selectedId;
        }
        isModelSelectorOpen = false;
        triggerHaptic('medium');
    }

    function openParametersModal() {
        isParametersModalOpen = true;
        triggerHaptic('light');
    }

    function handleParametersApply(event: CustomEvent<{
        temperature: number; topP: number; frequencyPenalty: number; presencePenalty: number
    }>) {
        temperature = event.detail.temperature;
        topP = event.detail.topP;
        frequencyPenalty = event.detail.frequencyPenalty;
        presencePenalty = event.detail.presencePenalty;
        isParametersModalOpen = false;
        triggerHaptic('medium');
    }
</script>

<svelte:body class:overflow-hidden={isOpen} class:touch-none={isOpen} />

{#if isOpen}
    <div class="fixed inset-0 z-[100] flex items-end sm:items-center justify-center pointer-events-auto">
        <div
                on:click={requestClose}
                class="absolute inset-0 bg-black/60 backdrop-blur-sm"
                transition:fade={{ duration: 150 }}
        ></div>

        <div
                class="relative z-10 w-full sm:max-w-md bg-tg-bg border border-tg-border rounded-t-[28px] sm:rounded-[28px] shadow-2xl flex flex-col overflow-hidden overscroll-none"
                style="max-height: 75dvh;"
                transition:slide={{ y: 100, duration: 250 }}
        >
            <div class="flex justify-between items-center px-5 pt-5 pb-3 flex-shrink-0 bg-tg-bg sticky top-0 z-20">
                <div class="min-w-0">
                    <h3 class="text-lg font-bold text-tg-text flex items-center gap-2">
                        <Settings2 size={18} class="text-tg-link" />
                        Настройки
                    </h3>
                    <p class="text-xs text-tg-hint mt-0.5">Параметры генерации и модели</p>
                </div>
                <button
                        on:click={requestClose}
                        class="p-2 bg-tg-card rounded-full text-tg-hint hover:text-tg-text transition-colors active:scale-95 flex-shrink-0 ml-3"
                >
                    <X size={18} />
                </button>
            </div>

            <div class="h-px bg-tg-border mx-5"></div>

            <div class="flex-1 min-h-0 overflow-y-auto scrollbar-none px-5 py-4 space-y-5" style="-webkit-overflow-scrolling: touch;">

                <!-- Модели по умолчанию -->
                <div class="space-y-3">
                    <h4 class="text-sm font-semibold text-tg-text flex items-center gap-2">
                        <Sparkles size={16} class="text-tg-link" /> Модели по умолчанию
                    </h4>

                    <button on:click={() => openModelSelector('text')} class="w-full flex items-center justify-between px-3 py-3 bg-tg-card border border-tg-border rounded-xl hover:bg-tg-card-hover active:scale-[0.99] transition-all text-left">
                        <div class="flex items-center gap-3 min-w-0">
                            <Sparkles size={18} class="text-tg-link shrink-0" />
                            <div class="min-w-0">
                                <div class="text-sm font-medium text-tg-text">Текстовая модель</div>
                                <div class="text-xs text-tg-hint truncate">{textModelName}</div>
                            </div>
                        </div>
                        <ChevronRight size={16} class="text-tg-hint shrink-0 ml-2" />
                    </button>

                    <button on:click={() => openModelSelector('image')} class="w-full flex items-center justify-between px-3 py-3 bg-tg-card border border-tg-border rounded-xl hover:bg-tg-card-hover active:scale-[0.99] transition-all text-left">
                        <div class="flex items-center gap-3 min-w-0">
                            <ImageIcon size={18} class="text-tg-link shrink-0" />
                            <div class="min-w-0">
                                <div class="text-sm font-medium text-tg-text">Модель для изображений</div>
                                <div class="text-xs text-tg-hint truncate">{imageModelName}</div>
                            </div>
                        </div>
                        <ChevronRight size={16} class="text-tg-hint shrink-0 ml-2" />
                    </button>
                </div>

                <div class="h-px bg-tg-border"></div>

                <!-- Параметры генерации -->
                <div class="space-y-3">
                    <div class="flex justify-between items-center">
                        <h4 class="text-sm font-semibold text-tg-text flex items-center gap-2">
                            Параметры генерации
                        </h4>
                        <button on:click={resetBotSettings} class="text-[11px] font-medium text-tg-destructive bg-tg-destructive/10 px-2.5 py-1.5 rounded-lg flex items-center gap-1.5 active:scale-95 transition-transform">
                            <RotateCcw size={12} /> Сбросить
                        </button>
                    </div>

                    <button
                            on:click={openParametersModal}
                            class="w-full flex items-center justify-between px-3 py-3 bg-tg-card border border-tg-border rounded-xl hover:bg-tg-card-hover active:scale-[0.99] transition-all text-left"
                    >
                        <div class="flex items-center gap-3 min-w-0">
                            <div class="min-w-0">
                                <div class="text-sm font-medium text-tg-text">Настроить поведение модели</div>
                                <div class="text-xs text-tg-hint truncate mt-0.5">
                                    Temp: {temperature.toFixed(2)} • Top P: {topP.toFixed(2)} • Freq: {frequencyPenalty.toFixed(2)}
                                </div>
                            </div>
                        </div>
                        <ChevronRight size={16} class="text-tg-hint shrink-0 ml-2" />
                    </button>
                </div>
            </div>

            <div class="h-px bg-tg-border mx-5"></div>

            <div class="px-5 pb-6 pt-4 flex-shrink-0 flex gap-3 bg-tg-bg">
                <button
                        on:click={requestClose}
                        class="flex-1 bg-tg-card text-tg-text font-semibold py-3.5 rounded-2xl flex items-center justify-center gap-2 active:scale-[0.98] transition-all border border-tg-border hover:bg-tg-card-hover"
                >
                    Отмена
                </button>
                <button
                        on:click={handleSave}
                        class="flex-1 bg-tg-button text-tg-button-text font-semibold py-3.5 rounded-2xl flex items-center justify-center gap-2 active:scale-[0.98] transition-all shadow-lg shadow-tg-button/20 hover:brightness-110"
                >
                    <Save size={18} /> Сохранить
                </button>
            </div>
        </div>
    </div>

    <ConfirmModal
            bind:isOpen={showUnsavedWarning}
            title="Несохраненные изменения"
            message="Вы точно хотите выйти? Все внесенные настройки не будут сохранены!"
            confirmText="Выйти"
            cancelText="Остаться"
            isDanger={true}
            on:confirm={handleForceClose}
    />

    <AiModelSelectorModal
            isOpen={isModelSelectorOpen}
            title={selectorTitle}
            models={selectorModels}
            selectedModelId={selectorSelectedId}
            userStatus={userStatus}
            on:select={handleModelSelect}
            on:close={() => isModelSelectorOpen = false}
    />

    <ParametersModal
            isOpen={isParametersModalOpen}
            initialTemperature={temperature}
            initialTopP={topP}
            initialFrequencyPenalty={frequencyPenalty}
            initialPresencePenalty={presencePenalty}
            on:apply={handleParametersApply}
            on:close={() => isParametersModalOpen = false}
    />
{/if}

<style>
    .scrollbar-none::-webkit-scrollbar { display: none; }
    .scrollbar-none { -ms-overflow-style: none; scrollbar-width: none; }
</style>