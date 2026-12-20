<script lang="ts">
    // ================================================================
    // ИМПОРТЫ
    // ================================================================
    import { slide, fade } from 'svelte/transition';
    import { X, Settings2, Save, ChevronRight, Sparkles, Image as ImageIcon } from 'lucide-svelte';
    import { createEventDispatcher } from 'svelte';
    import WebApp from "@twa-dev/sdk";
    import { appState } from "../../stores/socketStore";
    import ConfirmModal from './ConfirmModal.svelte';
    import AiModelSelectorModal from './AiModelSelectorModal.svelte';
    import ParametersModal from './ParametersModal.svelte';

    // ================================================================
    // ВХОДНЫЕ ПАРАМЕТРЫ И СОБЫТИЯ
    // ================================================================
    export let isOpen = false;

    const dispatch = createEventDispatcher<{
        close: void;
    }>();

    // ================================================================
    // КОНСТАНТЫ ПО УМОЛЧАНИЮ
    // Используются, если у пользователя ещё нет сохранённых overrides.
    // ================================================================
    const DEFAULTS = {
        temperature: 0.65,
        topP: 0.9,
        frequencyPenalty: 0.15,
        presencePenalty: 0.1
    } as const;

    // ================================================================
    // СОСТОЯНИЕ ФОРМЫ (то, что пользователь редактирует)
    // ВАЖНО: defaultAiModelId / defaultImageAiModelId ВСЕГДА строки.
    // Это инвариант — на него завязано строгое `===` в модалке селектора.
    // ================================================================
    let defaultAiModelId = '';
    let defaultImageAiModelId = '';
    let temperature = DEFAULTS.temperature;
    let topP = DEFAULTS.topP;
    let frequencyPenalty = DEFAULTS.frequencyPenalty;
    let presencePenalty = DEFAULTS.presencePenalty;

    // ================================================================
    // СОСТОЯНИЕ UI (вложенные модалки + подтверждение выхода)
    // ================================================================
    let showUnsavedWarning = false;
    let isModelSelectorOpen = false;
    let isParametersModalOpen = false;

    // ================================================================
    // КОНТЕКСТ СЕЛЕКТОРА МОДЕЛИ
    // Заполняется в openModelSelector(), читается в handleModelSelect().
    // Селектор один на два слота (text/image), поэтому контекст общий.
    // ================================================================
    let selectorTitle = '';
    let selectorModels: any[] = [];
    let selectorSelectedId = '';
    let selectorTarget: 'text' | 'image' = 'text';

    // ================================================================
    // СНИМОК НАЧАЛЬНОГО СОСТОЯНИЯ
    // null = модалка закрыта / ещё не инициализирована.
    // Не-null = "как было при открытии" — с ним сравниваем isDirty.
    // ================================================================
    let initialState: {
        defaultAiModelId: string;
        defaultImageAiModelId: string;
        temperature: number;
        topP: number;
        frequencyPenalty: number;
        presencePenalty: number;
    } | null = null;

    // ================================================================
    // ПРОИЗВОДНЫЕ ЗНАЧЕНИЯ ИЗ СТОРА
    // ================================================================
    $: currentUser = $appState?.user;
    $: aiModels = $appState?.ai_models || [];
    $: userStatus = currentUser?.status || 'free';

    // Человекочитаемые имена выбранных моделей для кнопок.
    // String() с обеих сторон — страховка от разного типа id в сторе.
    $: textModelName = aiModels.find(m => String(m.id) === String(defaultAiModelId))?.display_name || 'Не выбрано';
    $: imageModelName = aiModels.find(m => String(m.id) === String(defaultImageAiModelId))?.display_name || 'Не выбрано';

    // ================================================================
    // ИНИЦИПЛИЗАЦИЯ ПРИ ОТКРЫТИИ
    // Как только isOpen=true, currentUser загружен и снимка ещё нет —
    // заполняем форму из профиля пользователя и запоминаем снимок.
    // ================================================================
    $: if (isOpen && currentUser && initialState === null) {
        const overrides = currentUser.profile_overrides || {};

        // Модели: приоритет у сохранённых, иначе — первая подходящая из списка.
        // ВАЖНО: приводим к строке через String() — currentUser.ai_model_id может
        // прийти числом, а model.id из списка — строкой. Дальше по коду мы хотим
        // везде иметь string, чтобы сравнения `===` в модалке селектора работали.
        const textModelId = String(
            currentUser.ai_model_id
            ?? aiModels.find(m => m.type === 'llm')?.id
            ?? ''
        );
        const imageModelId = String(
            currentUser.image_ai_model_id
            ?? aiModels.find(m =>
                m.type === 'image' || /image|midjourney/i.test(m.display_name || '')
            )?.id
            ?? ''
        );

        defaultAiModelId = textModelId;
        defaultImageAiModelId = imageModelId;
        temperature = Number(overrides.temperature ?? DEFAULTS.temperature);
        topP = Number(overrides.top_p ?? DEFAULTS.topP);
        frequencyPenalty = Number(overrides.frequency_penalty ?? DEFAULTS.frequencyPenalty);
        presencePenalty = Number(overrides.presence_penalty ?? DEFAULTS.presencePenalty);

        initialState = {
            defaultAiModelId: textModelId,
            defaultImageAiModelId: imageModelId,
            temperature,
            topP,
            frequencyPenalty,
            presencePenalty
        };
    }

    // ================================================================
    // СБРОС ПРИ ЗАКРЫТИИ
    // Закрыли — забываем снимок. При следующем открытии всё перечитается
    // из стора заново (там уже будут свежие данные после сохранения).
    // ================================================================
    $: if (!isOpen && initialState !== null) {
        initialState = null;
        showUnsavedWarning = false;
    }

    // ================================================================
    // ПРОВЕРКА "ЕСТЬ ЛИ НЕСОХРАНЁННЫЕ ИЗМЕНЕНИЯ"
    // Сравниваем текущие значения со снимком. Пока снимка нет — не грязно
    // (защита от ложного срабатывания на этапе инициализации).
    // Все поля id — строки с обеих сторон (см. инвариант выше), поэтому
    // `!==` честный и не даёт ложных срабатываний при выборе той же модели.
    // ================================================================
    $: isDirty = initialState !== null && (
        defaultAiModelId !== initialState.defaultAiModelId ||
        defaultImageAiModelId !== initialState.defaultImageAiModelId ||
        temperature !== initialState.temperature ||
        topP !== initialState.topP ||
        frequencyPenalty !== initialState.frequencyPenalty ||
        presencePenalty !== initialState.presencePenalty
    );

    // ================================================================
    // ТАКТИЛЬНЫЙ ОТКЛИК (Telegram WebApp)
    // ================================================================
    function triggerHaptic(type: 'light' | 'medium' | 'error' = 'light') {
        WebApp.HapticFeedback?.impactOccurred(type);
    }

    // ================================================================
    // ЗАПРОС НА ЗАКРЫТИЕ
    // Грязно → показываем ConfirmModal. Чисто → закрываем сразу.
    // ================================================================
    function requestClose() {
        if (isDirty) {
            showUnsavedWarning = true;
            triggerHaptic('medium');
        } else {
            dispatch('close');
        }
    }

    // Пользователь подтвердил "выйти без сохранения".
    // showUnsavedWarning сбрасываем явно, т.к. ConfirmModal через bind:isOpen
    // может не успеть это сделать до размонтирования родителя.
    function handleForceClose() {
        showUnsavedWarning = false;
        dispatch('close');
    }

    // ================================================================
    // СОХРАНЕНИЕ
    // Отправляем на бэкенд, ждём 'ok' / 'error'. В обоих случаях закрываем
    // модалку — чтобы не блокировать UI, если бэкенд молчит.
    // ================================================================
    function handleSave() {
        triggerHaptic('medium');

        const payload = {
            ai_model_id: defaultAiModelId || null,
            image_ai_model_id: defaultImageAiModelId || null,
            profile_overrides: {
                temperature,
                top_p: topP,
                frequency_penalty: frequencyPenalty,
                presence_penalty: presencePenalty
            }
        };

        const push = appState.send('user:click_save_user_overrides', payload);
        const finish = () => dispatch('close');

        if (!push) {
            // send() вернул falsy — сокет не готов, просто закрываемся
            finish();
            return;
        }

        push.receive('ok', finish);
        push.receive('error', (err) => {
            console.error('Ошибка сохранения настроек:', err);
            finish();
        });
    }

    // ================================================================
    // ОТКРЫТИЕ СЕЛЕКТОРА МОДЕЛИ
    // target: 'text' — LLM, 'image' — генератор картинок.
    // Модалка сравнивает выбранный id с model.id строго через `===`,
    // поэтому ОБЕ стороны должны быть одного типа. Приводим id моделей
    // к строке прямо здесь, чтобы не трогать модалку и не зависеть от
    // того, в каком виде id пришёл из бэкенда (number или string).
    // ================================================================
    function openModelSelector(target: 'text' | 'image') {
        selectorTarget = target;

        // Утилита: копия массива моделей, где id — гарантированно строка
        const withStringIds = (list: any[]) => list.map(m => ({ ...m, id: String(m.id) }));

        if (target === 'text') {
            selectorTitle = 'Текстовая модель';
            selectorModels = withStringIds(aiModels.filter(m => m.type === 'llm'));
            selectorSelectedId = String(defaultAiModelId ?? '');
        } else {
            selectorTitle = 'Модель для изображений';
            selectorModels = withStringIds(aiModels.filter(m =>
                m.type === 'image' || /image|midjourney/i.test(m.display_name || '')
            ));
            selectorSelectedId = String(defaultImageAiModelId ?? '');
        }

        isModelSelectorOpen = true;
        triggerHaptic('light');
    }

    // Селектор вернул ID — пишем в нужный слот (по selectorTarget).
    // event.detail уже строка (см. withStringIds выше), поэтому инвариант
    // "defaultAiModelId / defaultImageAiModelId всегда string" сохраняется.
    function handleModelSelect(event: CustomEvent<string>) {
        if (selectorTarget === 'text') {
            defaultAiModelId = event.detail;
        } else {
            defaultImageAiModelId = event.detail;
        }
        isModelSelectorOpen = false;
        triggerHaptic('medium');
    }

    // ================================================================
    // МОДАЛКА ПАРАМЕТРОВ ГЕНЕРАЦИИ
    // ================================================================
    function openParametersModal() {
        isParametersModalOpen = true;
        triggerHaptic('light');
    }

    function handleParametersApply(event: CustomEvent<{
        temperature: number;
        topP: number;
        frequencyPenalty: number;
        presencePenalty: number;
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

                <div class="space-y-3">
                    <h4 class="text-sm font-semibold text-tg-text flex items-center gap-2">
                        Параметры генерации
                    </h4>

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