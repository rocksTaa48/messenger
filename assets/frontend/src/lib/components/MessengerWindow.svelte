<script lang="ts">
    import { onMount, onDestroy, tick, beforeUpdate, afterUpdate } from 'svelte';
    import {
        ChevronLeft,
        Mic,
        SendHorizontal,
        Loader2,
        Square,
        Settings,
        Play,
        Pause,
        X,
        Paperclip,
        Zap,
        Check,
    } from 'lucide-svelte';
    import { appState } from '../../stores/socketStore';
    import Message from "./partials/Message.svelte";
    import ChatSettingsModal from './ChatSettingsModal.svelte';
    import { createDraftManager } from '../../lib/actions/draftText';
    import { wallpaper } from '../../stores/sockets/wallpaper';
    import WebApp from "@twa-dev/sdk";
    import HintToast from "./partials/HintToast.svelte";

    let isChatSettingsOpen = false;

    let pendingAiModelId: string | null = null;
    let pendingImageAiModelId: string | null = null;
    let pendingOverrides: {
        temperature: number;
        topP: number;
        frequencyPenalty: number;
        presencePenalty: number;
    } | null = null;

    $: currentAiModelId =
        pendingAiModelId
        || $appState.active_chat?.ai_model_id
        || $appState.ai_model?.id
        || $appState.user.ai_model_id
        || null;

    $: currentImageAiModelId =
        pendingImageAiModelId
        || $appState.active_chat?.image_session?.ai_model_id
        || $appState.image_session?.ai_model_id
        || $appState.user.image_ai_model_id
        || null;

    $: currentTemperature =
        pendingOverrides?.temperature
        ?? $appState.active_chat?.profile_overrides?.temperature
        ?? $appState.user?.profile_overrides.temperature
        ?? $appState.profile_overrides?.temperature
        ?? 0.7;

    $: currentTopP =
        pendingOverrides?.topP
        ?? $appState.active_chat?.profile_overrides?.top_p
        ?? $appState.user?.profile_overrides.top_p
        ?? $appState.profile_overrides?.top_p
        ?? 1.0;

    $: currentFrequencyPenalty =
        pendingOverrides?.frequencyPenalty
        ?? $appState.active_chat?.profile_overrides?.frequency_penalty
        ?? $appState.user?.profile_overrides.frequency_penalty
        ?? $appState.profile_overrides?.frequency_penalty
        ?? 0.0;

    $: currentPresencePenalty =
        pendingOverrides?.presencePenalty
        ?? $appState.active_chat?.profile_overrides?.presence_penalty
        ?? $appState.user?.profile_overrides.presence_penalty
        ?? $appState.profile_overrides?.presence_penalty
        ?? 0.0;

    $: online = $appState?.status === 'connected'
    $: offline = !online;

    // =============================================================================================================
    // -------------------------------------- ASPECT RATIO для image session ---------------------------------------
    // =============================================================================================================
    const ASPECT_OPTIONS = ['9:16', '3:4', '1:1', '4:3', '16:9'] as const;
    type AspectRatio = (typeof ASPECT_OPTIONS)[number];

    const ASPECT_SHAPES: Record<AspectRatio, string> = {
        '9:16': 'w-[7px] h-[12px]',
        '3:4': 'w-[8px] h-[11px]',
        '1:1': 'w-[10px] h-[10px]',
        '4:3': 'w-[11px] h-[8px]',
        '16:9': 'w-[12px] h-[7px]'
    };

    const DEFAULT_ASPECT_RATIO: AspectRatio = '1:1';

    let imageAspectRatio: AspectRatio = DEFAULT_ASPECT_RATIO;
    let isAspectMenuOpen = false;
    let lastAspectChatId: string | null | undefined = undefined;

    // Синхронизация aspect_ratio из бэка, смотрим image_session.overrides.
    $: {
        const cid = activeChat?.id || null;   // '' → null, null → null
        const backendAspect =
            activeChat?.image_session?.overrides?.aspect_ratio
            || (cid ? $appState.image_session?.overrides?.aspect_ratio : null)
            || DEFAULT_ASPECT_RATIO;

        if (isImageSession && cid !== lastAspectChatId) {
            lastAspectChatId = cid;
            imageAspectRatio = backendAspect as AspectRatio;
        }
    }

    function pickAspect(ratio: AspectRatio) {
        imageAspectRatio = ratio;
        isAspectMenuOpen = false;
        triggerHaptic();
    }

    function handleAiModelSelect(event: CustomEvent<{
        aiModelId: string | null;
        imageAiModelId: string | null;
        temperature: number;
        topP: number;
        frequencyPenalty: number;
        presencePenalty: number;
    }>) {
        const { aiModelId, imageAiModelId, temperature, topP, frequencyPenalty, presencePenalty } = event.detail;
        const chatId = $appState.active_chat?.id;
        const overridesPayload = {
            temperature, top_p: topP,
            frequency_penalty: frequencyPenalty,
            presence_penalty: presencePenalty,
        };

        if (chatId) {
            // Обновляем существующий чат
            appState.send("chat:click_update_chat_insight", {
                chat_id: chatId,
                ai_model_id: aiModelId,
                image_ai_model_id: imageAiModelId,
                profile_overrides: overridesPayload
            });
        } else {
            // Сохраняем как pending для нового чата
            pendingAiModelId = aiModelId;
            pendingImageAiModelId = imageAiModelId;
            pendingOverrides = { temperature, topP, frequencyPenalty, presencePenalty };
        }
        isChatSettingsOpen = false;
    }

    // =================================== Реактивные данные из стора ==================================================
    $: activeChat = $appState?.active_chat;
    $: messages = activeChat ? [...(activeChat.messages || [])] : [];
    $: isImageSession = activeChat?.is_image_session === true || $appState.nav_context?.params?.is_image_session || false;
    $: aiModels = $appState?.ai_models || [];

    $: isGenerating = messages.some(msg => msg.is_streaming === true) || false;
    $: lastStreamingAssistant = [...messages].reverse().find(m => m.role === 'assistant' && m.is_streaming === true);
    $: isAwaitingFirstToken = !!activeChat?.awaiting_response;

    $: isThink = !!lastStreamingAssistant && (lastStreamingAssistant.content || '').trim().length === 0;
    $: isTyping = !!lastStreamingAssistant && (lastStreamingAssistant.content || '').trim().length > 0;
    $: currentChatInfo = $appState?.chats_list.find(c =>
        c.id && activeChat?.id && String(c.id) === String(activeChat.id)
    );
    $: isThinking = messages.length > 0 && !activeChat?.title && !currentChatInfo?.title;
    $: chatName = activeChat?.title || currentChatInfo?.title || (isThinking ? "Придумываю название" : (activeChat ? "Новый чат" : "Ассистент"));
    $: drafts.syncForChat($appState.active_chat?.id ?? null);


    // === Рефы ===
    let scrollContainer: HTMLDivElement;
    let textareaElement: HTMLTextAreaElement;

    // === Состояние UI ===
    let newMessageText = "";
    let isLoadingMoreMessages = false;
    let isPaginationEnabled = false;
    let hasInitialScrollDone = false;
    let isNearBottom = true;
    let scrollState: { expectedFirstId: string | number | null; } | null = null;
    let prevMessagesCount = 0;
    let prevLastId: string | number | null = null;

    const TRIGGER_THRESHOLD = 200;
    let wasInTriggerZone = false;
    let scrollHeightBeforeLoad = 0;

    const drafts = createDraftManager({
        getChatId: () => $appState.active_chat?.id ?? null,
        getText: () => newMessageText,
        setText: (t) => { newMessageText = t; },
        afterLoad: async () => { await tick(); autoGrow(); },
    });

    // ================================================= АУДИОЗАПИСЬ ==================================================
    const MAX_RECORDING_SECONDS = 60;
    let isRecording = false;
    let mediaRecorder: MediaRecorder | null = null;
    let mediaStream: MediaStream | null = null;
    let audioChunks: Blob[] = [];
    let recordedAudioBlob: Blob | null = null;
    let recordedAudioUrl: string | null = null;
    let recordedDuration = 0;
    let recordingElapsed = 0;
    let recordingTimer: ReturnType<typeof setInterval> | null = null;
    let audioPlayer: HTMLAudioElement | null = null;
    let isPlaying = false;
    let playbackProgress = 0;
    let waveformBars: number[] = [];

    function generateWaveform() {
        waveformBars = Array.from({ length: 32 }, () => 20 + Math.random() * 80);
    }

    async function startRecording() {
        if (isRecording) return;
        try {
            const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
            mediaStream = stream;
            let mimeType = 'audio/webm';
            if (typeof MediaRecorder !== 'undefined') {
                if (MediaRecorder.isTypeSupported('audio/webm;codecs=opus')) mimeType = 'audio/webm;codecs=opus';
                else if (MediaRecorder.isTypeSupported('audio/mp4')) mimeType = 'audio/mp4';
            }
            mediaRecorder = new MediaRecorder(stream, { mimeType });
            audioChunks = [];
            mediaRecorder.ondataavailable = (e: BlobEvent) => { if (e.data.size > 0) audioChunks.push(e.data); };
            mediaRecorder.onstop = () => {
                const blob = new Blob(audioChunks, { type: mimeType });
                recordedAudioBlob = blob;
                recordedAudioUrl = URL.createObjectURL(blob);
                recordedDuration = Math.max(1, recordingElapsed);
                generateWaveform();
                audioChunks = [];
                stopTracks();
            };
            mediaRecorder.start();
            isRecording = true;
            recordingElapsed = 0;
            recordingTimer = setInterval(() => {
                recordingElapsed += 1;
                if (recordingElapsed >= MAX_RECORDING_SECONDS) stopRecording();
            }, 1000);
            if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('medium');
        } catch (e) {
            console.error('Recording error:', e);
            isRecording = false;
            stopTracks();
        }
    }

    function stopRecording() {
        if (recordingTimer) { clearInterval(recordingTimer); recordingTimer = null; }
        if (mediaRecorder && mediaRecorder.state !== 'inactive') mediaRecorder.stop();
        isRecording = false;
    }

    function stopTracks() {
        if (mediaStream) {
            mediaStream.getTracks().forEach(t => t.stop());
            mediaStream = null;
        }
    }

    function togglePlayback() {
        if (!recordedAudioUrl) return;
        if (!audioPlayer) {
            audioPlayer = new Audio(recordedAudioUrl);
            audioPlayer.addEventListener('timeupdate', () => {
                if (audioPlayer && audioPlayer.duration) playbackProgress = (audioPlayer.currentTime / audioPlayer.duration) * 100;
            });
            audioPlayer.addEventListener('ended', () => {
                isPlaying = false;
                playbackProgress = 0;
                if (audioPlayer) audioPlayer.currentTime = 0;
            });
        }
        if (isPlaying) { audioPlayer.pause(); isPlaying = false; }
        else { audioPlayer.play(); isPlaying = true; }
    }

    function removeAudio() {
        if (audioPlayer) { audioPlayer.pause(); audioPlayer.src = ''; audioPlayer = null; }
        if (recordedAudioUrl) URL.revokeObjectURL(recordedAudioUrl);
        recordedAudioBlob = null;
        recordedAudioUrl = null;
        recordedDuration = 0;
        isPlaying = false;
        playbackProgress = 0;
        waveformBars = [];
    }

    function formatDuration(seconds: number): string {
        const m = Math.floor(seconds / 60);
        const s = Math.floor(seconds % 60);
        return `${m}:${s.toString().padStart(2, '0')}`;
    }

    function formatTime(isoString: string): string {
        if (!isoString) return "";
        try { return new Date(isoString).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }); }
        catch (e) { return ""; }
    }

    // ================================================= ИЗОБРАЖЕНИЯ ==============================================
    const MAX_IMAGE_SIZE = 6 * 1024 * 1024;          // 6MB
    const MAX_IMAGE_DIMENSION = 5712;                 // по большей стороне
    const ALLOWED_IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/jpg', 'image/webp'];

    // Прикреплённая картинка - максимум одна
    let attachedImage: {
        file: File;
        previewUrl: string;   // blob: URL для optimistic
        width: number;
        height: number;
    } | null = null;

    let attachedImageOverview: {
        previewUrl: string;
        isExpanded: boolean;
    } | null = null;

    let fileInputElement: HTMLInputElement;

    // Открываем системный пикер
    function triggerImagePicker() {
        fileInputElement?.click();
    }

    // Валидация + чтение размеров. Только после этого кладём в состояние.
    async function handleImageSelect(event: Event) {
        const input = event.target as HTMLInputElement;
        const file = input.files?.[0];
        input.value = '';
        if (!file) return;

        if (!ALLOWED_IMAGE_TYPES.includes(file.type)) {
            alert('Только JPEG, PNG или WebP');
            return;
        }
        if (file.size > MAX_IMAGE_SIZE) {
            alert('Файл больше 5 МБ');
            return;
        }

        // Узнаём реальные размеры — без этого не проверить 5712px
        const url = URL.createObjectURL(file);
        const img = new Image();

        img.onload = () => {
            if (img.width > MAX_IMAGE_DIMENSION || img.height > MAX_IMAGE_DIMENSION) {
                URL.revokeObjectURL(url);
                alert(`Максимальная сторона — ${MAX_IMAGE_DIMENSION}px`);
                return;
            }
            // Если уже была прикреплена другая — освобождаем старый blob
            removeAttachedImage();
            attachedImage = {
                file,
                previewUrl: url,
                width: img.width,
                height: img.height,
            };
        };
        img.onerror = () => {
            URL.revokeObjectURL(url);
            alert('Не удалось прочитать изображение');
        };
        img.src = url;
    }

    // Удалить вложение (и освободить URL)
    function removeAttachedImage() {
        if (!attachedImage) return;
        URL.revokeObjectURL(attachedImage.previewUrl);
        attachedImage = null;
    }

    async function openImageViewer() {
        if (!attachedImage) return;

        triggerHaptic();
        attachedImageOverview = { previewUrl: attachedImage.previewUrl, isExpanded: false };
        await tick();
        requestAnimationFrame(() => {
            if (attachedImageOverview) attachedImageOverview = { ...attachedImageOverview, isExpanded: true };
        });
    }

    function closeImageViewer() {
        if (!attachedImageOverview) return;
        attachedImageOverview = { ...attachedImageOverview, isExpanded: false };
        setTimeout(() => {
            if (attachedImageOverview && !attachedImageOverview.isExpanded) attachedImageOverview = null;
        }, 300);
    }

    // =========================================== ANY =======================================================

    function scrollToBottomImmediate() {
        if (scrollContainer) scrollContainer.scrollTop = scrollContainer.scrollHeight;
    }

    async function scrollToBottom() {
        await tick();
        scrollToBottomImmediate();
    }

    function handleScroll() {
        if (!scrollContainer) return;
        const st = scrollContainer.scrollTop;
        isNearBottom = (scrollContainer.scrollHeight - st - scrollContainer.clientHeight) < 150;
        const inTriggerZone = st < TRIGGER_THRESHOLD;
        if (!inTriggerZone) { wasInTriggerZone = false; }
        if (inTriggerZone && !wasInTriggerZone && isPaginationEnabled && !isLoadingMoreMessages && activeChat?.has_more_messages) {
            wasInTriggerZone = true;
            loadMoreMessages();
        }
    }

    function loadMoreMessages() {
        if (!scrollContainer || !activeChat?.has_more_messages || !isPaginationEnabled || isLoadingMoreMessages) return;
        isLoadingMoreMessages = true;
        scrollHeightBeforeLoad = scrollContainer.scrollHeight;
        scrollState = { expectedFirstId: messages[0]?.id ?? null };
        const timeoutId = setTimeout(() => {
            if (isLoadingMoreMessages) { isLoadingMoreMessages = false; scrollState = null; }
        }, 10000);
        appState.send('chat:load_more_messages', { chat_id: String(activeChat.id) })
            .receive('ok', () => clearTimeout(timeoutId))
            .receive('error', () => { clearTimeout(timeoutId); scrollState = null; isLoadingMoreMessages = false; });
    }

    onMount(() => {
        const vv = window.visualViewport;
        const onVV = () => {
            const wasNearBottom = isNearBottom;
            requestAnimationFrame(() => { if (wasNearBottom) scrollToBottomImmediate(); });
        };
        vv?.addEventListener('resize', onVV);
        return () => { vv?.removeEventListener('resize', onVV); };
    });

    onDestroy(() => {
        drafts.flush();
        stopRecording();
        stopTracks();
        if (recordingTimer) clearInterval(recordingTimer);
        if (audioPlayer) { audioPlayer.pause(); audioPlayer = null; }
        if (recordedAudioUrl) URL.revokeObjectURL(recordedAudioUrl);
        if (attachedImage) URL.revokeObjectURL(attachedImage.previewUrl);
        textareaElement?.blur();
    });

    beforeUpdate(() => {
        prevMessagesCount = messages.length;
        prevLastId = messages[messages.length - 1]?.id ?? null;
    });

    afterUpdate(() => {
        if (!scrollContainer) return;
        if (!hasInitialScrollDone && messages.length > 0) {
            scrollToBottomImmediate();
            hasInitialScrollDone = true;
            isPaginationEnabled = true;
            handleScroll();
            return;
        }
        if (isLoadingMoreMessages && scrollState) {
            const currentFirstId = messages[0]?.id ?? null;
            if (currentFirstId !== scrollState.expectedFirstId) {
                const heightDiff = scrollContainer.scrollHeight - scrollHeightBeforeLoad;
                if (heightDiff > 0) scrollContainer.scrollTop += heightDiff;
                scrollState = null;
                isLoadingMoreMessages = false;
            }
            return;
        }
        if (isAwaitingFirstToken && isNearBottom) { scrollToBottomImmediate(); return; }
        if (isGenerating && isNearBottom) { scrollToBottomImmediate(); return; }
        if (!isLoadingMoreMessages && messages.length > prevMessagesCount && messages[messages.length - 1]?.id !== prevLastId && isNearBottom) {
            scrollToBottomImmediate();
        }
        const lastMsg = messages[messages.length - 1];
        if (lastMsg?.error && isNearBottom) { scrollToBottomImmediate(); return; }
    });

    function handleSend() {
        const text = newMessageText.trim();
        const hasImage = !!attachedImage;
        if (!text && !hasImage) return;
        if (offline) return
        const chatId = $appState.active_chat?.id;

        // Дополнительные настройки чата
        const overridesToSend = pendingOverrides || {
            temperature: currentTemperature, topP: currentTopP,
            frequencyPenalty: currentFrequencyPenalty, presencePenalty: currentPresencePenalty
        };

        // Дополнительные настройки генерации изображения
        const imageOverridesToSend = isImageSession ? { aspect_ratio: imageAspectRatio } : undefined;

        // === Ветка с картинкой ===
        if (hasImage) {
            // previewUrl НЕ ревокаем — store использует его в оптимистичном сообщении
            appState.sendMessageWithImage(
                attachedImage!.file,
                text,
                attachedImage!.previewUrl,
                attachedImage!.width,
                attachedImage!.height,
                chatId ? null : pendingAiModelId,
                chatId ? null : pendingImageAiModelId,
                chatId ? null : overridesToSend,
            );
            attachedImage = null;
            newMessageText = "";
            if (textareaElement) textareaElement.style.height = 'auto';
            isNearBottom = true;
            pendingOverrides = null;
            pendingAiModelId = null;
            pendingImageAiModelId = null;
            drafts.clear();
            scrollToBottom();
            return;
        }

        // === Текстовая ветка ===
        appState.sendMessage(
            text,
            chatId ? null : pendingAiModelId,
            chatId ? null : pendingImageAiModelId,
            chatId ? null : overridesToSend,
            imageOverridesToSend,
        );
        newMessageText = "";
        if (textareaElement) textareaElement.style.height = 'auto';
        isNearBottom = true;
        pendingOverrides = null;
        pendingAiModelId = null;
        pendingImageAiModelId = null;
        drafts.clear();
        scrollToBottom();
    }

    function handleStop() {
        const chatId = $appState.active_chat?.id;
        if (!chatId || !isGenerating) return;
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('medium');
        appState.stopGeneration(chatId);
    }

    function handleKeyDown(event: KeyboardEvent) {
        if (event.key === 'Enter' && event.ctrlKey) {
            event.preventDefault();
            if (isGenerating) return;
            handleSend();
        }
    }

    function handleSendAudio() {
        if (!recordedAudioBlob) return;
        if (offline) return;
        const roundedDuration = Math.ceil(recordedDuration);
        const chatId = $appState.active_chat?.id;
        const overridesToSend = pendingOverrides || {
            temperature: currentTemperature, topP: currentTopP,
            frequencyPenalty: currentFrequencyPenalty, presencePenalty: currentPresencePenalty
        };

        // Дополнительные настройки генерации изображения
        const imageOverridesToSend = isImageSession ? { aspect_ratio: imageAspectRatio } : undefined;

        appState.sendVoiceMessage(
            recordedAudioBlob,
            chatId ? null : pendingAiModelId,
            chatId ? null : pendingImageAiModelId,
            overridesToSend,
            roundedDuration,
            imageOverridesToSend,
        );
        removeAudio();
        isNearBottom = true;
        pendingOverrides = null;
        pendingAiModelId = null;
        pendingImageAiModelId = null;
        scrollToBottom();
    }

    function autoGrow() {
        if (!textareaElement) return;
        textareaElement.style.height = 'auto';
        const newHeight = Math.min(textareaElement.scrollHeight, 120);
        textareaElement.style.height = `${newHeight}px`;
    }

    function handleInput() {
        autoGrow();
        drafts.scheduleSave();
    }

    function handleClose() { isChatSettingsOpen = false; }
    function handleImageLoaded() {
        if (isNearBottom && scrollContainer) scrollToBottomImmediate();
    }
    function triggerHaptic() {
        const tg = (window as any).Telegram?.WebApp;
        if (tg?.HapticFeedback) {
            tg.HapticFeedback.impactOccurred('light');
        }
    }
</script>

<div class="relative flex flex-col h-full w-full min-w-0 bg-tg-bg rounded-[48px] text-tg-text font-sans overflow-hidden">
    <!-- WALLPAPER -->
    <div class="chat-wallpaper chat-wallpaper--{$wallpaper} absolute inset-0 z-0 pointer-events-none" aria-hidden="true"></div>

    <!-- ШАПКА ЧАТА -->
    <header class="absolute top-0 left-0 right-0 z-30 px-3 pt-3 pb-2 flex items-center gap-2 pointer-events-none">
        <div on:click={() => appState.goBack()} class="pointer-events-auto cursor-pointer w-11 h-11 rounded-full
        transition-all bg-tg-bg/60 backdrop-blur-xl border border-tg-border shadow-lg shadow-black/20 text-tg-link
        active:scale-95 transition-all flex items-center justify-center flex-shrink-0">
            <span class="mr-0.75 px-3.5 py-3.5"><ChevronLeft size={22} strokeWidth={2.5} /></span>
        </div>
        <div class="pointer-events-auto flex-1 min-w-0 h-11 rounded-full transition-all bg-tg-bg/60 backdrop-blur-xl border
             border-tg-border shadow-lg shadow-black/20 flex items-center justify-center px-5">
            <div class="flex flex-col items-center min-w-0 leading-tight">
                <span class="text-[13px] font-bold tracking-tight truncate max-w-full transition-all duration-300 {isThinking ? 'text-tg-link/80 animate-pulse' : 'text-tg-text'}">
                    {chatName}
                    {#if isThinking}<span class="inline-block animate-pulse">...</span>{/if}
                </span>
                <span class="text-[10px] font-medium transition-colors duration-300 {(isGenerating || (isImageSession && isAwaitingFirstToken)) ? 'text-tg-link' : 'text-emerald-500/80'}">
                    {#if isImageSession && isAwaitingFirstToken}
                        <span class="inline-flex items-center gap-1"><span class="animate-pulse">generating</span><span class="flex gap-0.5"><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0s"></span><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0.2s"></span><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0.4s"></span></span></span>
                    {:else if isTyping}
                        <span class="inline-flex items-center gap-1"><span class="animate-pulse">typing</span><span class="flex gap-0.5"><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0s"></span><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0.2s"></span><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0.4s"></span></span></span>
                    {:else if isThink}
                        <span class="inline-flex items-center gap-1"><span class="animate-pulse">thinking</span><span class="flex gap-0.5"><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0s"></span><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0.2s"></span><span class="w-1 h-1 bg-current rounded-full animate-bounce" style="animation-delay: 0.4s"></span></span></span>
                    {:else}online{/if}
                </span>
            </div>
        </div>
        <div on:click={() => { isChatSettingsOpen = true; if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('light'); }}
             class="pointer-events-auto w-11 h-11 rounded-full bg-tg-bg/60 backdrop-blur-xl border
             border-tg-border shadow-lg shadow-black/20 text-tg-link active:scale-95 transition-all
             flex items-center justify-center flex-shrink-0 cursor-pointer"
        >
            <Settings size={20} strokeWidth={2.5} />
        </div>
    </header>

    <!-- ЗОНА СООБЩЕНИЙ -->
    <div bind:this={scrollContainer} on:scroll={handleScroll} class="relative z-10 flex-1 scrollbar-none overflow-y-auto" style="overscroll-behavior-y: contain; overflow-anchor: none;">
        <div class="px-3 pt-[68px] pb-[calc(72px+env(safe-area-inset-bottom,0px))] flex flex-col gap-2">
            <div class="h-2 w-full flex-shrink-0">
                {#if isLoadingMoreMessages && activeChat?.has_more_messages}
                    <div class="flex justify-center py-3"><span class="text-tg-hint text-xs animate-pulse">Загрузка истории...</span></div>
                {/if}
            </div>
            <Message {messages} {isImageSession} {aiModels} {formatTime} on:imageLoaded={handleImageLoaded} />
        </div>
    </div>

    <!-- ДРОПАП СООТНОШЕНИЯ СТОРОН -->
    {#if isImageSession}
        <div
                class="absolute right-1.5 bottom-[calc(70px+env(safe-area-inset-bottom,0px))] z-20"
                data-aspect-menu
        >
            <div class="relative">
                <button
                        type="button"
                        on:click={() => (isAspectMenuOpen = !isAspectMenuOpen)}
                        class="inline-flex items-center rounded-full gap-1 bg-tg-card/60 hover:bg-tg-card/80
                       backdrop-blur-md text-tg-text text-[10px] font-medium border border-tg-border ring-1 ring-black/10
                       shadow-lg shadow-black/10 active:scale-95 transition-all"
                        title="Соотношение сторон"
                        aria-haspopup="menu"
                        aria-expanded={isAspectMenuOpen}
                >
                <span class="w-3 h-3 flex items-center justify-center flex-shrink-0">
                    <span class="block border-[1.5px] border-current rounded-[3px] opacity-85 transition-all {ASPECT_SHAPES[imageAspectRatio]}"></span>
                </span>
                    <span class="font-mono font-bold text-[10px]">{imageAspectRatio}</span>
                </button>

                {#if isAspectMenuOpen}
                    <div
                            class="absolute bottom-full right-0 mb-1.5 z-40 min-w-[96px] rounded-xl
                           bg-tg-card/80 backdrop-blur-xl border border-tg-border/60
                           shadow-lg shadow-black/25 overflow-hidden py-0.5"
                            role="menu"
                    >
                        {#each ASPECT_OPTIONS as ratio}
                            <button
                                    type="button"
                                    on:click={() => pickAspect(ratio)}
                                    class="w-full flex items-center justify-between gap-2 px-2.5 py-1.5 text-[11px] font-medium transition-colors
                                   {imageAspectRatio === ratio
                                     ? 'text-tg-link bg-tg-link/15'
                                     : 'text-tg-text hover:bg-tg-card-hover/60'}"
                                    role="menuitem"
                            >
                            <span class="inline-flex items-center gap-2">
                                <span class="w-3.5 h-3.5 flex items-center justify-center flex-shrink-0">
                                    <span class="block border-[1.5px] border-current rounded-[2px] opacity-85 {ASPECT_SHAPES[ratio]}"></span>
                                </span>
                                <span class="font-mono">{ratio}</span>
                            </span>
                                {#if imageAspectRatio === ratio}
                                    <Check size={11} strokeWidth={3} />
                                {/if}
                            </button>
                        {/each}
                    </div>
                {/if}
            </div>
        </div>
    {/if}

    <!-- ФУТЕР -->
    <footer class="absolute bottom-4 left-0 right-0 z-30 w-full px-3 pt-2 pb-2 pb-safe">

        <!-- Превью прикреплённой картинки -->
        {#if attachedImage}
            <div class="mb-2 pl-1 flex">
                <div class="relative inline-block">
                    <img
                            src={attachedImage.previewUrl}
                            alt="Attachment preview"
                            class="block h-16 w-16 object-cover rounded-xl border border-tg-border shadow-md cursor-pointer active:scale-95 transition-transform"
                            on:click={openImageViewer}
                    />
                    <button
                            type="button"
                            on:click={removeAttachedImage}
                            class="absolute -top-1.5 -right-1.5 z-10 w-5 h-5 p-0 rounded-full bg-black/70 backdrop-blur border border-white/20 flex items-center justify-center text-white hover:bg-tg-destructive active:scale-95 transition-all"
                            title="Удалить"
                    >
                        <X size={12} strokeWidth={2.5} class="shrink-0" />
                    </button>
                </div>
            </div>
        {/if}

        <div class="flex items-end gap-2">

            <div class="flex-1 border border-tg-border rounded-[20px] px-3.5 py-1 flex items-center gap-2
            focus-within:border-tg-link/30 transition-all min-h-[44px] bg-tg-bg/60 backdrop-blur-xl"
            >
                {#if isRecording}
                    <!-- Запись идёт -->
                    <div class="flex-1 flex items-center gap-2 h-7 select-none">
                        <div class="w-2 h-2 bg-tg-destructive rounded-full animate-pulse flex-shrink-0"></div>
                        <span class="text-tg-destructive text-sm font-medium whitespace-nowrap flex-shrink-0">Запись</span>
                        <span class="text-tg-text text-sm font-mono ml-auto flex-shrink-0">{formatDuration(recordingElapsed)}</span>
                        <span class="text-tg-hint text-xs flex-shrink-0">/ {formatDuration(MAX_RECORDING_SECONDS)}</span>
                    </div>

                {:else if recordedAudioBlob}
                    <!-- Аудио готово: прослушать можно, отправить только если онлайн -->
                    <div class="flex-1 flex items-center gap-2 h-7 select-none">
                        <button
                                on:click={togglePlayback}
                                class="w-7 h-7 rounded-full bg-tg-button hover:brightness-110 active:scale-95 transition-all flex items-center justify-center flex-shrink-0 overflow-hidden"
                                title={isPlaying ? "Пауза" : "Прослушать"}
                        >
                            {#if isPlaying}
                                <span class="w-3.5 h-3.5 flex items-center justify-center"><Pause size={12} fill="currentColor" class="text-tg-button-text" /></span>
                            {:else}
                                <span class="w-3.5 h-3.5 flex items-center justify-center"><Play size={12} fill="currentColor" class="text-tg-button-text" /></span>
                            {/if}
                        </button>
                        <div class="flex-1 flex items-center gap-[2px] h-full overflow-hidden">
                            {#each waveformBars as h, i}
                                <div class="w-[2px] rounded-full transition-colors {(i / waveformBars.length) * 100 <= playbackProgress ? 'bg-tg-button' : 'bg-tg-text/25'}" style="height: {h}%"></div>
                            {/each}
                        </div>
                        <span class="text-[10px] text-tg-hint font-mono flex-shrink-0 whitespace-nowrap">{formatDuration(recordedDuration)}</span>
                        <button on:click={removeAudio} class="text-tg-hint hover:text-tg-text transition-colors flex-shrink-0 p-1 flex items-center justify-center -mr-1" title="Удалить"><X size={14} /></button>
                    </div>

                {:else}
                    <!-- Скрепка: disabled offline -->
                    {#if !attachedImage}
                        <button
                                type="button"
                                on:click={triggerImagePicker}
                                disabled={offline}
                                class="transition-all flex-shrink-0 p-0.5 {offline ? 'text-tg-hint/50 cursor-not-allowed' : 'text-tg-link active:scale-90'}"
                                title={offline ? 'Нет соединения' : 'Прикрепить изображение'}
                        >
                            <Paperclip size={16} strokeWidth={1.5} />
                        </button>
                    {/if}

                    <!-- Textarea активна даже без сети: юзер может писать сообщение -->
                    <textarea
                            bind:this={textareaElement}
                            bind:value={newMessageText}
                            on:input={handleInput}
                            on:keydown={handleKeyDown}
                            rows="1"
                            placeholder="Message"
                            class="flex-1 bg-transparent text-base font-medium focus:outline-none placeholder-tg-hint
                             text-tg-text resize-none h-7 max-h-[120px] py-0.5 leading-relaxed scrollbar-none block"
                    ></textarea>
                {/if}
            </div>

            <div class="w-[40px] h-[40px] rounded rounded-full transition-all bg-tg-bg/60 backdrop-blur-xl border
            border-tg-border flex items-center justify-center flex-shrink-0 mb-[2px]"
            >
                {#if isRecording}
                    <!-- Stop recording всегда активна: пусть остановит -->
                    <button on:click={stopRecording} class="p-2 flex items-center justify-center active:scale-95 transition-all" title="Остановить запись">
                        <div class="w-6 h-6 bg-tg-button rounded-md flex items-center justify-center shadow-lg shadow-tg-button/30"><div class="w-2.5 h-2.5 bg-tg-button-text rounded-[2px]"></div></div>
                    </button>

                {:else if recordedAudioBlob}
                    <!-- Send Audio: не активна offline -->
                    <button
                            on:click={handleSendAudio}
                            disabled={offline}
                            class="transition-all p-2 flex items-center justify-center {offline ? 'text-tg-hint/50 cursor-not-allowed' : 'text-tg-link hover:scale-105 active:scale-95'}"
                            title={offline ? 'Нет соединения' : 'Отправить аудио'}
                    >
                        <SendHorizontal size={20} />
                    </button>

                {:else if isAwaitingFirstToken}
                    <!-- disabled в оригинале -->
                    <button disabled class="p-2 flex items-center justify-center text-tg-hint/50 cursor-not-allowed" title="Ожидание ответа"><Loader2 size={20} class="animate-spin" /></button>

                {:else if isGenerating}
                    <!-- Stop generation оставляем активной всегда -->
                    <button on:click={handleStop} class="p-2 flex items-center justify-center transition-all {isTyping ? 'text-tg-destructive hover:opacity-80 hover:scale-105 active:scale-95' : 'text-tg-hint hover:text-tg-text'}" title={isTyping ? "Остановить генерацию" : "Отменить запрос"}><Square size={20} strokeWidth={2.5} fill={isTyping ? "currentColor" : "none"} /></button>

                {:else if newMessageText.trim().length > 0 || attachedImage}
                    <!-- Send видна, но серая если offline -->
                    <button
                            on:click={handleSend}
                            disabled={offline}
                            class="transition-all p-2 flex items-center justify-center {offline ? 'text-tg-hint/50 cursor-not-allowed' : 'text-tg-link hover:scale-105 active:scale-95'}"
                            title={offline ? 'Нет соединения' : 'Отправить'}
                    >
                        <SendHorizontal size={20} />
                    </button>

                {:else}
                    <!-- Mic: disabled если offline -->
                    <button
                            on:click={startRecording}
                            disabled={offline}
                            class="transition-all p-2 flex items-center justify-center {offline ? 'text-tg-hint/50 cursor-not-allowed' : 'text-tg-link hover:scale-105 active:scale-95'}"
                            title={offline ? 'Нет соединения' : 'Записать аудио'}
                    >
                        <Mic size={20} />
                    </button>
                {/if}
            </div>
        </div>

        <input
                bind:this={fileInputElement}
                type="file"
                accept="image/jpeg,image/png,image/jpg,image/webp"
                class="hidden"
                on:change={handleImageSelect}
        />
    </footer>

    <!-- Модалка предпросмотра прикрепленного изображения -->
    {#if attachedImage && attachedImageOverview}
        <div class="fixed inset-0 z-[100] flex flex-col">
            <!-- Размытый тёмный фон -->
            <div
                    class="absolute inset-0 bg-black/80 backdrop-blur-2xl transition-opacity duration-300 ease-out"
                    class:opacity-100={attachedImageOverview.isExpanded}
                    class:opacity-0={!attachedImageOverview.isExpanded}
            ></div>

            <!-- Картинка по центру -->
            <div
                    class="relative flex-1 flex items-center justify-center p-4 transition-opacity duration-300 ease-out"
                    class:opacity-100={attachedImageOverview.isExpanded}
                    class:opacity-0={!attachedImageOverview.isExpanded}
            >
                <button
                        type="button"
                        on:click={closeImageViewer}
                        class="absolute top-16 right-6 z-20 w-10 h-10 rounded-full bg-white/10 backdrop-blur-xl border border-white/50
                    flex items-center justify-center text-white hover:bg-white/20 active:scale-95 transition-all shadow-lg shadow-black/30"
                        title="Закрыть"
                >
                    <X size={20} strokeWidth={2.5} class="shrink-0" />
                </button>

                <img
                        src={attachedImageOverview.previewUrl}
                        alt="Full size preview"
                        data-overview-keep
                        class="max-w-[95vw] max-h-[90vh] object-contain rounded-lg shadow-2xl select-none"
                        draggable="false"
                />
            </div>
        </div>
    {/if}

    <!-- Шторка выбора ChatSettings -->
    <ChatSettingsModal
            bind:isOpen={isChatSettingsOpen}
            currentAiModelId={currentAiModelId}
            currentImageAiModelId={currentImageAiModelId}
            currentFrequencyPenalty={currentFrequencyPenalty}
            currentPresencePenalty={currentPresencePenalty}
            currentTopP={currentTopP}
            currentTemperature={currentTemperature}
            currentTier={$appState.user?.status || 'free'}
            isImageSession={isImageSession}
            on:apply={handleAiModelSelect}
            on:close={handleClose}
    />
</div>
{#if isImageSession}
    <HintToast
            id="hint_hello_new_user_image_session_chat_v1"
            title="Добро пожаловать в генератор изображений!"
            text="Это чат с генеративной AI моделью.
            Она умеет только создавать изображения, или редактировать загруженные вами по описанию."
            accentColor="indigo"
            position="bottom"
    >
        <Zap slot="icon" class="w-5 h-5 text-tg-link/60" />
    </HintToast>
    <HintToast
            id="hint_settings_new_user_image_session_chat_v1"
            after="hint_hello_new_user_image_session_chat_v1"
            title="Окно настроек"
            text="Здесь можно сменить модель."
            accentColor="indigo"
            position="top"
    >
        <Settings slot="icon" class="w-5 h-5 text-tg-link/60" />
    </HintToast>
    {:else}
    <HintToast
            id="hint_hello_new_user_completion_chat_v1"
            title="Добро пожаловать в чат бота!"
            text="Это чат с AI ассистентом, он умеет понимать речь, текст и принимать изображения."
            accentColor="indigo"
            position="bottom"
    >
        <Zap slot="icon" class="w-5 h-5 text-tg-link/60" />
    </HintToast>
    <HintToast
            id="hint_settings_new_user_completion_chat_v1"
            after="hint_hello_new_user_completion_chat_v1"
            title="Окно настроек"
            text="Здесь можно сменить модель и задать некоторые параметры отзывчивости."
            accentColor="indigo"
            position="top"
    >
        <Settings slot="icon" class="w-5 h-5 text-tg-link/60" />
    </HintToast>
    {/if}
<svelte:window
        on:pointerdown={(e) => {
            const target = e.target as HTMLElement;
            if (target.closest('[data-overview-keep]')) return;
            if (attachedImageOverview) closeImageViewer();
            if (isAspectMenuOpen && !target.closest('[data-aspect-menu]')) isAspectMenuOpen = false;
        }}
/>

<style>
    .scrollbar-none::-webkit-scrollbar { display: none; }
    .scrollbar-none { -ms-overflow-style: none; scrollbar-width: none; }
    .pb-safe { padding-bottom: calc(0.5rem + env(safe-area-inset-bottom, 0px)); }
</style>