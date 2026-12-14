<script lang="ts">
    import { MicVocal, Ban, RotateCw, SkipForward, X } from 'lucide-svelte';
    import { renderMarkdown } from '../../markdown';
    import Icons from './Icons.svelte';
    import { appState } from '../../../stores/socketStore';
    import { sendImageToTelegram } from '../../../stores/sockets/chat';
    import { createEventDispatcher, tick } from 'svelte';
    import { imageOverview, type ImageOverviewDetail } from '../../actions/imageOverview'
    import { longPressText, type LongPressTextDetail } from '../../actions/longPressText';

    export let isImageSession = false;

    // =================================================================================================================
    // -------------------------------------- ПРОСМОТР IMAGE ДОЛГИМ НАЖАТИЕМ -------------------------------------------
    // =================================================================================================================

    let overviewState: {
        msg: any;
        rect: DOMRect;
        isExpanded: boolean;
    } | null = null;

    async function openImageOverview(msg: any, detail: ImageOverviewDetail) {
        overviewState = {
            msg,
            rect: detail.rect,
            isExpanded: false
        };

        await tick();
        requestAnimationFrame(() => {
            if (overviewState) {
                overviewState = { ...overviewState, isExpanded: true };
            }
        });
    }

    function closeImageOverview() {
        if (!overviewState) return;

        overviewState = { ...overviewState, isExpanded: false };

        setTimeout(() => {
            if (overviewState && !overviewState.isExpanded) {
                overviewState = null;
            }
        }, 300);
    }

    function getOverviewStyle(state: NonNullable<typeof overviewState>) {
        const { rect, isExpanded } = state;

        if (!isExpanded) {
            return `
            top: ${rect.top}px;
            left: ${rect.left}px;
            width: ${rect.width}px;
            height: ${rect.height}px;
            border-radius: 20px;
        `;
        }

        const padding = 20;
        const maxWidth = window.innerWidth - padding * 2;
        const maxHeight = window.innerHeight - padding * 2;
        const aspectRatio = rect.width / rect.height;

        let targetWidth = maxWidth;
        let targetHeight = targetWidth / aspectRatio;

        if (targetHeight > maxHeight) {
            targetHeight = maxHeight;
            targetWidth = targetHeight * aspectRatio;
        }

        const targetLeft = (window.innerWidth - targetWidth) / 2;
        const targetTop = (window.innerHeight - targetHeight) / 2;

        return `
        top: ${targetTop}px;
        left: ${targetLeft}px;
        width: ${targetWidth}px;
        height: ${targetHeight}px;
        border-radius: 24px;
    `;
    }


    function handleDownloadFromOverview(msg: any) {
        if (window.Telegram?.WebApp?.HapticFeedback) {
            window.Telegram.WebApp.HapticFeedback.impactOccurred('light');
        }
        handleSendToTelegram(msg);
        closeImageOverview();
    }

    // =================================================================================================================
    // -------------------------------------- ПРОСМОТР TEXT ДОЛГИМ НАЖАТИЕМ --------------------------------------------
    // =================================================================================================================

    let textOverview: {
        text: string;
        isExpanded: boolean;
    } | null = null;

    async function openTextOverview(detail: LongPressTextDetail) {
        if (!detail.text?.trim()) return;   // пусто — ничего не открываем

        (window as any).Telegram?.WebApp?.HapticFeedback?.impactOccurred?.('light');

        textOverview = { text: detail.text, isExpanded: false };
        await tick();
        requestAnimationFrame(() => {
            if (textOverview) textOverview = { ...textOverview, isExpanded: true };
        });
    }

    function closeTextOverview() {
        if (!textOverview) return;
        textOverview = { ...textOverview, isExpanded: false };
        setTimeout(() => {
            if (textOverview && !textOverview.isExpanded) textOverview = null;
        }, 300);
    }

    // =================================================================================================================
    // ------------------------------------------- MESSAGE FUNC'S ------------------------------------------------------
    // =================================================================================================================

    export let messages: Array<{
        id: string | number;
        role: string;
        content: string;
        status: string;
        created_at: string;
        is_streaming?: boolean;
        is_audio?: boolean;
        is_aborted?: boolean;
        error?: string;
        is_pending?: boolean;
        temp_id?: string;
        ai_model_id: number | string;
        image_url?: string;
        image_media_type?: string;
        image_error?: string;
        image_width?: number;
        image_height?: number;
        image_ai_model_id?: number | string;
    }>;
    export let aiModels: Array<any> = [];

    $: awaiting = $appState?.active_chat?.awaiting_response ?? false;
    $: activeModelId = $appState?.active_chat?.ai_model_id;

    const dispatch = createEventDispatcher();

    function getProvider(modelId: number | string | undefined): string {
        if (!modelId) return 'default';
        const model = aiModels.find(m => String(m.id) === String(modelId));
        return model?.provider || 'default';
    }

    function formatTime(isoString: string): string {
        if (!isoString) return "";
        try {
            const date = new Date(isoString);
            const day = date.getDate();
            const month = date.toLocaleString('ru-RU', { month: 'short' }).replace('.', '');
            const time = date.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
            return `${day} ${month}, ${time}`;
        } catch (e) {
            return "";
        }
    }

    function handleContentClick(event: MouseEvent) {
        const target = event.target as HTMLElement;
        const btn = target.closest('[data-copy-code]') as HTMLButtonElement | null;
        if (!btn) return;

        const container = btn.closest('.code-block, .copy-block');
        if (!container) return;

        const source = container.querySelector('pre code') || container.querySelector('[data-copy-source]');
        if (!source) return;

        const text = source.textContent || '';
        navigator.clipboard.writeText(text).then(() => {
            const label = btn.querySelector('span');
            const prev = label?.textContent ?? 'Копировать';
            if (label) label.textContent = 'Скопировано';
            btn.classList.add('is-copied');
            setTimeout(() => {
                if (label) label.textContent = prev;
                btn.classList.remove('is-copied');
            }, 1500);
        }).catch(e => console.warn('copy failed', e));
    }

    function handleSendToTelegram(msg: any) {
        sendImageToTelegram(msg.image_url);
    }
</script>

{#each messages as msg (msg.id)}
    {#if msg.role === 'assistant'}
        <div class="group flex w-full flex-col items-start max-w-[85%] mb-4">
            {#if msg.is_pending && isImageSession}
                <!-- Аватар-скелетон, пока картинка генерится -->
                <div class="relative w-8 h-8 rounded-full overflow-hidden bg-tg-card border border-tg-border shadow-sm mb-2">
                    <div class="absolute inset-0 -translate-x-full animate-shimmer bg-gradient-to-r from-transparent via-tg-text/[0.12] to-transparent skew-x-12"></div>
                </div>
            {:else}
                <div class="w-8 h-8 rounded-full bg-tg-link flex items-center justify-center text-tg-bg shadow-sm mb-2">
                    <Icons provider={getProvider(msg.image_ai_model_id ?? msg.ai_model_id)} size={16} />
                </div>
            {/if}

            {#if msg.status === 'error'}
                <!-- Ошибка: показываем бабл и кнопку Retry -->
                <div class="w-full px-4 py-2.5 text-xs font-medium border rounded-[20px] relative break-words shadow-md text-left bg-tg-destructive/10 border-tg-destructive/25 text-tg-destructive rounded-tl-sm">
                    <div class="leading-relaxed flex items-center justify-between gap-3">
                        <span class="flex-1">{msg.image_error || msg.error || 'Ошибка генерации'}</span>
                        <button
                                type="button"
                                on:click={() => appState.retryLastMessage(msg.id)}
                                class="inline-flex items-center justify-center w-10 h-10 rounded-full bg-tg-destructive/15 hover:bg-tg-destructive/25 active:bg-tg-destructive/35 text-tg-destructive transition-colors shrink-0"
                                title="Повторить"
                        >
                            <span class="flex items-center justify-center">
                                <RotateCw size={18} strokeWidth={2.5} />
                            </span>
                        </button>
                    </div>
                </div>

            {:else if msg.image_url}
                <!-- Успешная картинка -->
                <div use:imageOverview={{
                    onOpen: (detail) => openImageOverview(msg, detail)
                }}
                        class="relative w-full max-w-[280px] rounded-[20px] overflow-hidden border border-tg-border shadow-md bg-black/20 select-none touch-pan-y transition-transform duration-200 active:scale-[0.98]"
                        class:opacity-0={overviewState?.msg.id === msg.id}
                        style={msg.image_width && msg.image_height ? `aspect-ratio: ${msg.image_width} / ${msg.image_height};` : 'aspect-ratio: 1 / 1;'}
                >
                    <img
                            src={msg.image_url}
                            alt="Generated image"
                            loading="eager"
                            draggable="false"
                            class="block w-full h-full object-cover animate-reveal pointer-events-none select-none"
                            on:load={() => dispatch('imageLoaded')}
                    />
                    <div class="absolute bottom-2 left-2 right-2 flex items-center justify-between">
                        <div class="px-2 py-1 rounded-full bg-black/40 backdrop-blur-md text-[9px] font-bold text-white/70">
                            {formatTime(msg.created_at)}
                        </div>
                        <button
                                type="button"
                                on:pointerdown|stopPropagation
                                on:click={() => handleSendToTelegram(msg)}
                                class="w-7 h-7 rounded-full bg-black/40 backdrop-blur-md flex items-center justify-center text-white/70 hover:text-white hover:bg-black/60 active:scale-95 transition-all flex-shrink-0"
                                title="Отправить в Telegram"
                        >
                            <svg class="w-3.5 h-3.5 flex-shrink-0" fill="none" viewBox="0 0 24 24" stroke="currentColor"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M4 16v1a3 3 0 003 3h10a3 3 0 003-3v-1m-4-4l-4 4m0 0l-4-4m4 4V4" /></svg>
                        </button>
                    </div>
                </div>

            {:else if msg.is_pending}
                <!-- Скелетон только для картинки (is_pending ставится только для image_session) -->
                <div class="w-full max-w-[280px] rounded-[20px] border border-tg-border bg-tg-card p-1.5 flex flex-col relative overflow-hidden"
                     style={msg.image_width && msg.image_height ? `aspect-ratio: ${msg.image_width} / ${msg.image_height};` : 'aspect-ratio: 1 / 1;'}>
                    <div class="absolute inset-0 -translate-x-full animate-shimmer bg-gradient-to-r from-transparent via-tg-text/[0.08] to-transparent skew-x-12"></div>
                    <div class="flex-1 bg-tg-card/50 rounded-[14px] flex items-center justify-center relative z-10">
                        <svg class="w-8 h-8 text-tg-hint/40" fill="none" viewBox="0 0 24 24" stroke="currentColor"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M4 16l4.586-4.586a2 2 0 012.828 0L16 16m-2-2l1.586-1.586a2 2 0 012.828 0L20 14m-6-6h.01M6 20h12a2 2 0 002-2V6a2 2 0 002-2H6a2 2 0 00-2 2v12a2 2 0 002 2z" /></svg>
                    </div>
                </div>

            {:else}
                <!-- Текст (включая is_streaming, status === 'pending', skipped, completed, aborted) -->
                <div class="w-full px-4 py-2.5 text-xs font-medium border rounded-[20px] relative break-words shadow-md text-left bg-tg-card border-tg-border text-tg-text rounded-tl-sm">
                    <div class="message-content"
                         on:click={handleContentClick}
                         use:longPressText={{ text: msg.content, onOpen: openTextOverview }}
                    >
                        {#if msg.is_streaming}
                            <p class="leading-relaxed whitespace-pre-wrap">{msg.content}</p>
                        {:else}
                            {@html renderMarkdown(msg.content)}
                        {/if}
                    </div>
                    <div class="flex items-center justify-between gap-2 mt-1 select-none">
                        <span class="text-[9px] font-bold opacity-40">{formatTime(msg.created_at)}</span>
                        <div class="flex items-center gap-1">
                            {#if msg.status === 'skipped'}
                                <span class="text-[9px] font-bold opacity-40 flex items-center gap-1 text-yellow-500/70" title="Пропущено">
                                    <SkipForward size={12} strokeWidth={2.5} />
                                </span>
                            {/if}
                            {#if msg.is_aborted}
                                <span class="text-[9px] font-bold opacity-40 flex items-center gap-1">
                                    <Ban size={12} strokeWidth={2.5} />
                                </span>
                            {/if}
                        </div>
                    </div>
                </div>
            {/if}
        </div>

    {:else if msg.role === 'user'}
        <div class="group flex flex-col items-end w-full mb-4 gap-1">

            <!-- Прикреплённое пользователем изображение -->
            {#if msg.image_url}
                <div
                        class="relative max-w-[280px] w-full rounded-[20px] overflow-hidden border border-tg-link/30 shadow-md bg-black/20 select-none"
                        style={msg.image_width && msg.image_height
                                ? `aspect-ratio: ${msg.image_width} / ${msg.image_height};`
                                : 'aspect-ratio: 1 / 1;'}
                >
                    <img
                            src={msg.image_url}
                            alt="Attached image"
                            loading="eager"
                            draggable="false"
                            class="block w-full h-full object-cover animate-reveal pointer-events-none select-none"
                    />
                    <!-- Если текста нет — время поверх картинки -->
                    {#if !msg.content}
                        <div class="absolute bottom-1.5 right-2 flex items-center gap-1 select-none">
                            {#if msg.status === 'skipped'}
                                <span class="text-[9px] font-bold opacity-60 flex items-center gap-1 text-yellow-500/80" title="Пропущено">
                                    <SkipForward size={11} strokeWidth={2.5} />
                                </span>
                            {/if}
                            <span class="px-1.5 py-0.5 rounded-full bg-black/50 backdrop-blur-md text-[9px] font-bold text-white/90">
                                {formatTime(msg.created_at)}
                            </span>
                        </div>
                    {/if}
                </div>
            {/if}

            <!-- Текстовый пузырь: показываем только если есть текст -->
            {#if msg.content}
                <div class="max-w-[85%] px-4 py-2.5 text-xs font-medium border rounded-[20px] relative break-words shadow-md text-left bg-tg-button/20 border-tg-button/30 text-tg-text rounded-tr-sm">
                    <div class="message-content" on:click={handleContentClick}>
                        <p class="leading-relaxed whitespace-pre-wrap">{msg.content}</p>
                    </div>
                    <div class="flex items-center justify-between gap-2 mt-1 select-none">
                        <span class="text-[9px] font-bold opacity-40">{formatTime(msg.created_at)}</span>
                        <div class="flex items-center gap-1">
                            {#if msg.status === 'skipped'}
                                <span class="text-[9px] font-bold opacity-40 flex items-center gap-1 text-yellow-500/70" title="Пропущено">
                                    <SkipForward size={12} strokeWidth={2.5} />
                                </span>
                            {/if}
                            {#if msg.is_audio}
                                <span class="text-[9px] font-bold opacity-40 flex items-center gap-1">
                                    <MicVocal size={12} strokeWidth={2.5} />
                                </span>
                            {/if}
                        </div>
                    </div>
                </div>
            {/if}

            {#if msg.status === 'error' && !awaiting}
                <div class="flex items-center gap-2 px-2 py-1">
                    <span class="text-[10px] font-medium text-tg-destructive/80">{msg.error || 'Не удалось отправить'}</span>
                    <button
                            type="button"
                            on:click={() => appState.retryLastMessage(msg.id)}
                            class="inline-flex items-center justify-center w-8 h-8 rounded-full bg-tg-destructive/15 hover:bg-tg-destructive/25 active:bg-tg-destructive/35 text-tg-destructive transition-colors shrink-0"
                            title="Повторить"
                    >
                        <span class="flex items-center justify-center">
                            <RotateCw size={16} strokeWidth={2.5} />
                        </span>
                    </button>
                </div>
            {/if}
        </div>
    {/if}
{/each}

<svelte:window
        on:pointerdown={(e) => {
        const target = e.target as HTMLElement;
        if (target.closest('[data-overview-keep]')) return;

        if (overviewState?.isExpanded) {
            closeImageOverview();
        }
        if (textOverview?.isExpanded) {
            closeTextOverview();
        }
    }}
/>

<!-- iOS стайл Оверлей IMAGE -->
{#if overviewState}
    <div
            class="fixed inset-0 z-20 select-none touch-none overscroll-none"
            on:touchmove|preventDefault
            on:wheel|preventDefault
    >
        <!-- Размытый тёмный фон -->
        <div
                class="absolute inset-0 bg-black/75 backdrop-blur-xl transition-opacity duration-300 ease-out"
                class:opacity-100={overviewState.isExpanded}
                class:opacity-0={!overviewState.isExpanded}
        ></div>

        <!-- Летающая картинка (z-10) -->
        <div class="fixed z-10 overflow-hidden shadow-2xl border border-white/15 bg-black/40 will-change-[top,left,width,height]"
             style="{getOverviewStyle(overviewState)} transition: all 320ms cubic-bezier(0.22, 1.15, 0.36, 1);"
        >
            <img
                    src={overviewState.msg.image_url}
                    alt="Preview"
                    draggable="false"
                    class="w-full h-full object-cover select-none"
            />
        </div>

        <!-- Панель кнопок, низ экрана и поверх картинки (z-20) -->
        <div
                data-overview-keep
                class="fixed bottom-[96px] left-1/2 -translate-x-1/2 z-20 flex items-center gap-6 transition-all duration-300 ease-out"
                class:opacity-100={overviewState.isExpanded}
                class:translate-y-0={overviewState.isExpanded}
                class:opacity-0={!overviewState.isExpanded}
                class:translate-y-4={!overviewState.isExpanded}
        >
            <!-- Кнопка Отправить/Скачать в бота -->
            <button type="button"
                    on:click={() => handleDownloadFromOverview(overviewState.msg)}
                    class="relative w-18 h-18 rounded-full overflow-hidden border border-white/80 flex
                     items-center justify-center text-white shadow-xl bg-tg-button/70 hover:bg-tg-button/80
                      active:scale-90 transition-[background-color,transform] duration-150"
                    title="Отправить в Telegram"
            >
                <div class="absolute inset-0 bg-tg-button filter blur-xl -z-10"></div>

                <svg class="w-8 h-8 relative z-10" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2.2" d="M4 16v1a3 3 0 003 3h10a3 3 0 003-3v-1m-4-4l-4 4m0 0l-4-4m4 4V4" />
                </svg>
            </button>
        </div>
    </div>
{/if}

<!-- iOS Style overlay TEXT -->
{#if textOverview}
    <div class="fixed inset-0 z-40 flex flex-col">
        <!-- Размытый тёмный фон -->
        <div
                class="absolute inset-0 bg-black/80 backdrop-blur-2xl transition-opacity duration-300 ease-out"
                class:opacity-100={textOverview.isExpanded}
                class:opacity-0={!textOverview.isExpanded}
        ></div>

        <!-- Контейнер контента -->
        <div    data-overview-keep
                class="relative z-10 flex flex-col h-full transition-all duration-300 ease-out"
                class:opacity-100={textOverview.isExpanded}
                class:opacity-0={!textOverview.isExpanded}
                class:scale-[0.96]={!textOverview.isExpanded}
                class:scale-100={textOverview.isExpanded}
        >
            <!-- Кнопка закрытия (единственный способ закрыть) -->
            <button
                    type="button"
                    on:click={closeTextOverview}
                    class="absolute top-16 right-6 z-20 w-10 h-10 rounded-full bg-white/10 backdrop-blur-xl border border-white/50
                    flex items-center justify-center text-white hover:bg-white/20 active:scale-95 transition-all shadow-lg shadow-black/30"
                    title="Закрыть"
            >
                <X size={20} strokeWidth={2.5} class="shrink-0" />
            </button>

            <!-- Скроллящийся текст, выделяемый -->
            <div class="flex-1 overflow-y-auto scrollbar-none px-5 pt-24 pb-24">
                <div
                        class="text-overlay-content text-sm leading-relaxed text-white/90 max-w-3xl mx-auto"
                        on:click={handleContentClick}
                >
                    {@html renderMarkdown(textOverview.text)}
                </div>
            </div>
        </div>
    </div>
{/if}
<style>
    /* Сброс отступов по краям бабла — иначе первый/последний <p> раздувают пузырь */
    .message-content :global(> *:first-child) { margin-top: 0; }
    .message-content :global(> *:last-child)  { margin-bottom: 0; }

    .message-content :global(p) {
        margin: 0.35rem 0;
        line-height: 1.6;
    }

    .message-content :global(ul),
    .message-content :global(ol) {
        margin: 0.35rem 0;
        padding-left: 1.15rem;
    }
    .message-content :global(ul) { list-style: disc; }
    .message-content :global(ol) { list-style: decimal; }
    .message-content :global(li) { margin: 0.15rem 0; }
    .message-content :global(li > p) { margin: 0; }

    .message-content :global(code) {
        background: rgba(255,255,255,0.08);
        padding: 0.1rem 0.35rem;
        border-radius: 4px;
        font-size: 0.85em;
        font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    }
    .message-content :global(pre) {
        background: rgba(0,0,0,0.4);
        padding: 0.75rem 1rem;
        border-radius: 12px;
        overflow-x: auto;
        margin: 0.5rem 0;
        font-size: 0.8em;
    }
    .message-content :global(pre code) {
        background: transparent;
        padding: 0;
        font-size: 1em;
    }

    .message-content :global(a) {
        color: #4ea6ea;
        text-decoration: underline;
        text-underline-offset: 2px;
        word-break: break-all;
    }

    .message-content :global(blockquote) {
        border-left: 3px solid rgba(255,255,255,0.2);
        padding-left: 0.75rem;
        color: rgba(255,255,255,0.7);
        margin: 0.5rem 0;
    }

    .message-content :global(h1),
    .message-content :global(h2),
    .message-content :global(h3),
    .message-content :global(h4) {
        font-weight: 700;
        margin: 0.6rem 0 0.3rem;
        line-height: 1.3;
    }
    .message-content :global(h1) { font-size: 1.15em; }
    .message-content :global(h2) { font-size: 1.05em; }
    .message-content :global(h3) { font-size: 1em; }
    .message-content :global(h4) { font-size: 0.95em; }

    .message-content :global(hr) {
        border: none;
        border-top: 1px solid rgba(255,255,255,0.1);
        margin: 0.75rem 0;
    }

    .message-content :global(table) {
        border-collapse: collapse;
        margin: 0.5rem 0;
        font-size: 0.9em;
        display: block;
        overflow-x: auto;
        max-width: 100%;
    }
    .message-content :global(th),
    .message-content :global(td) {
        border: 1px solid rgba(255,255,255,0.15);
        padding: 0.35rem 0.6rem;
        text-align: left;
    }
    .message-content :global(th) {
        background: rgba(255,255,255,0.05);
        font-weight: 600;
    }

    .message-content :global(img) {
        max-width: 100%;
        border-radius: 8px;
        margin: 0.35rem 0;
    }

    .message-content :global(.code-block) {
        margin: 0.6rem 0;
        border: 1px solid rgba(255,255,255,0.08);
        border-radius: 12px;
        overflow: hidden;
        background: rgba(0,0,0,0.4);
    }

    .message-content :global(.code-block__header) {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 0.35rem 0.6rem;
        background: rgba(255,255,255,0.03);
        border-bottom: 1px solid rgba(255,255,255,0.06);
        font-size: 0.7em;
    }

    .message-content :global(.code-block__lang) {
        color: rgba(255,255,255,0.5);
        font-family: ui-monospace, monospace;
        text-transform: lowercase;
        letter-spacing: 0.02em;
    }

    .message-content :global(.code-block__copy) {
        display: inline-flex;
        align-items: center;
        gap: 0.35rem;
        padding: 0.2rem 0.5rem;
        border-radius: 6px;
        color: rgba(255,255,255,0.6);
        background: transparent;
        transition: background 120ms ease, color 120ms ease;
        cursor: pointer;
        font-size: 1em;
    }
    .message-content :global(.code-block__copy:hover) {
        background: rgba(255,255,255,0.08);
        color: #fff;
    }
    .message-content :global(.code-block__copy--ok) {
        color: #4ade80;
    }

    .message-content :global(.code-block pre) {
        margin: 0;
        border-radius: 0;
        background: transparent;
    }

    .message-content :global(.copy-block) {
        margin: 0.6rem 0;
        border: 1px solid rgba(255,255,255,0.08);
        border-radius: 12px;
        overflow: hidden;
        background: rgba(255,255,255,0.02);
    }

    .message-content :global(.copy-block__header) {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 0.35rem 0.6rem;
        background: rgba(255,255,255,0.03);
        border-bottom: 1px solid rgba(255,255,255,0.06);
        font-size: 0.7em;
    }

    .message-content :global(.copy-block__label) {
        color: rgba(255,255,255,0.5);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        font-weight: 600;
    }

    .message-content :global(.copy-block__btn) {
        display: inline-flex;
        align-items: center;
        gap: 0.35rem;
        padding: 0.2rem 0.5rem;
        border-radius: 6px;
        color: rgba(255,255,255,0.6);
        background: transparent;
        transition: background 120ms ease, color 120ms ease;
        cursor: pointer;
        font-size: 1em;
    }
    .message-content :global(.copy-block__btn:hover) {
        background: rgba(255,255,255,0.08);
        color: #fff;
    }
    .message-content :global(.copy-block__btn.is-copied) {
        color: #4ade80;
    }

    /* Тело — обычный читаемый текст, не monospace */
    .message-content :global(.copy-block__body) {
        padding: 0.75rem 1rem;
        white-space: pre-wrap;
        word-break: break-word;
        line-height: 1.55;
        color: #e5e7eb;
        font-size: 1em;
        font-family: inherit;
    }

    .message-content :global(strong) { font-weight: 700; color: #fff; }
    .message-content :global(em) { font-style: italic; }

    @keyframes shimmer {
        100% {
            transform: translateX(200%) skewX(12deg);
        }
    }

    .animate-shimmer {
        /* Начинаем движение за пределами карточки слева */
        transform: translateX(-100%) skewX(12deg);
        animation: shimmer 1.6s infinite linear;
    }

    img {
        opacity: 0;
        filter: blur(8px);
        transform: scale(0.98);
        animation: revealImage 0.5s cubic-bezier(0.22, 1, 0.36, 1) forwards;
    }

    @keyframes revealImage {
        to {
            opacity: 1;
            filter: blur(0);
            transform: scale(1);
        }
    }

    .text-overlay-content,
    .text-overlay-content :global(*) {
        user-select: text !important;
        -webkit-user-select: text !important;
        -webkit-touch-callout: default;
    }
</style>