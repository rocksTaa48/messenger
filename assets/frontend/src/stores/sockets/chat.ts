import type { Channel } from 'phoenix';
import { send, update } from './core';

export function registerChatListeners(channel: Channel) {
    // ==========================================
    // [CHAT] Обновление названия чата
    // ==========================================
    channel.on('chat_title_update', (payload: { chat_id: string; title: string }) => {
        update(state => {
            const targetId = String(payload.chat_id);
            const chats_list = state.chats_list.map(chat =>
                (chat.id && String(chat.id) === targetId) ? { ...chat, title: payload.title } : chat
            );
            let active_chat = state.active_chat;
            if (active_chat) {
                const activeId = String(active_chat.id || '');
                if (activeId === targetId || activeId === '') {
                    active_chat = { ...active_chat, id: active_chat.id || payload.chat_id, title: payload.title };
                }
            }
            return { ...state, chats_list, active_chat };
        });
    });

    channel.on('chat_title_error', (payload: { chat_id: string; reason: string }) => {
        console.warn(`[ChatNameCreator] Ошибка генерации названия для чата ${payload.chat_id}: ${payload.reason}`);
    });

    // ==========================================
    // [AI] Транскрибация аудио
    // ==========================================
    channel.on('ai:transcript_done', (payload: {
        temp_id: string;
        chat_id: string;
        message_id: number;
        text: string;
        ai_model_id?: string;
        profile_overrides?: any;
        image_session?: any;
    }) => {
        update(state => {
            if (!state.active_chat) return state;
            const messages = state.active_chat.messages.map(msg =>
                msg.temp_id === payload.temp_id ? {
                    ...msg, id: payload.message_id, content: payload.text,
                    ai_model_id: payload.ai_model_id || msg.ai_model_id, is_transcripted: true, is_pending: false,
                } : msg
            );
            return {
                ...state,
                active_chat: {
                    ...state.active_chat, id: state.active_chat.id || payload.chat_id,
                    ai_model_id: payload.ai_model_id || state.active_chat.ai_model_id,
                    profile_overrides: payload.profile_overrides ?? state.active_chat.profile_overrides,
                    image_session: payload.image_session || state.active_chat.image_session,
                    messages,
                },
            };
        });
    });

    channel.on('ai:transcript_error', (payload: { temp_id: string; chat_id?: string | null; reason: string }) => {
        console.error('[Transcript] error:', payload.reason);
        update(state => {
            if (!state.active_chat) return state;
            const messages = state.active_chat.messages.map(msg =>
                msg.temp_id === payload.temp_id ? { ...msg, is_transcripted: true, is_pending: false, error: true, content: '' } : msg
            );
            return { ...state, active_chat: { ...state.active_chat, awaiting_response: false, messages } };
        });
    });
}

// ============================================================================
// ДЕЙСТВИЯ ЧАТОВ
// ============================================================================
export function sendMessage(
    text: string,
    aiModelId: string | null = null,
    imageAiModelId: string | null = null,
    profileOverrides?: { temperature: number, topP: number, frequencyPenalty: number, presencePenalty: number },
    imageOverrides?: { aspect_ratio?: string }
) {
    if (!text.trim()) return;

    const tempId = `temp-${Date.now()}`;
    let currentChatId: string | null = null;
    let isImageSession = false;

    update(state => {
        currentChatId = state.active_chat?.id || null;
        isImageSession = !currentChatId && (state.nav_context?.params?.is_image_session || false);
        const activeChat = state.active_chat || { id: '', messages: [], group_id: state.nav_context.params?.group_id };

        // Меняем все предыдущие error на skipped
        const cleanedMessages = activeChat.messages.map(msg =>
            msg.status === 'error' ? { ...msg, status: 'skipped', error: undefined, image_error: undefined } : msg
        );

        const newMessage = {
            id: tempId,
            role: 'user',
            temp_id: tempId,
            content: text,
            status: 'pending',
            created_at: new Date().toISOString(),
            is_pending: true
        };

        return {
            ...state,
            active_chat: {
                ...activeChat,
                awaiting_response: true,
                last_error_reason: null,
                messages: [...cleanedMessages, newMessage]
            },
        };
    });

    const overrides = profileOverrides ? {
        temperature: profileOverrides.temperature,
        top_p: profileOverrides.topP,
        frequency_penalty: profileOverrides.frequencyPenalty,
        presence_penalty: profileOverrides.presencePenalty,
    } : undefined;

    const pushRequest = send('chat:click_submit_message', {
        chat_id: currentChatId,
        text,
        temp_id: tempId,
        ...(currentChatId ? {} : {
            ai_model_id: aiModelId ? Number(aiModelId) : undefined,
            image_ai_model_id: imageAiModelId ? Number(imageAiModelId) : undefined,
            profile_overrides: overrides,
            is_image_session: isImageSession
        }),
        ...(imageOverrides ? { image_overrides: imageOverrides } : {}),
    });

    if (!pushRequest) {
        update(state => state.active_chat ? { ...state, active_chat: { ...state.active_chat, awaiting_response: false } } : state);
        return;
    }

    // ============================================================================================
    // Если is_image_session true → придёт {ai_model_id, overrides, ...}.
    // Если false → бэк отдаёт %{} (пустой объект).
    // ============================================================================================
    pushRequest.receive('ok', (payload: {
        chat_id: string;
        message_id: number;
        ai_model_id: string;
        profile_overrides?: any;
        image_session?: Record<string, any> | null;
    }) => {
        update(state => {
            if (!state.active_chat) return state;
            const messages = state.active_chat.messages.map(msg =>
                msg.id === tempId ? { ...msg, id: payload.message_id, is_pending: false, status: 'completed' } : msg
            );

            // ========================================================================================
            // Подхватываем image_session из reply.
            // ========================================================================================
            const incomingImageSession = payload.image_session;
            const hasImageSession =
                !!incomingImageSession &&
                typeof incomingImageSession === 'object' &&
                Object.keys(incomingImageSession).length > 0;
            return {
                ...state,
                // ====================================================================================
                // Пишем image_session в state только если пришло не пустое %{} значение.
                // ====================================================================================
                ...(hasImageSession ? { image_session: incomingImageSession } : {}),
                active_chat: {
                    ...state.active_chat,
                    id: payload.chat_id,
                    ai_model_id: payload.ai_model_id,
                    messages,
                    profile_overrides: payload.profile_overrides ?? state.active_chat.profile_overrides
                },
            };
        });
    });

    pushRequest.receive('error', () => {
        update(state => {
            if (!state.active_chat) return state;
            const messages = state.active_chat.messages.map(msg =>
                msg.id === tempId ? { ...msg, is_pending: false, status: 'error', error: 'Ошибка отправки' } : msg
            );
            return {
                ...state,
                active_chat: { ...state.active_chat, awaiting_response: false, last_error_reason: 'push_error', messages }
            };
        });
    });
}

export function sendVoiceMessage(
    blob: Blob,
    aiModelId: string | null = null,
    imageAiModelId: string | null = null,
    profileOverrides?: any,
    durationSeconds: number = 0,
    imageOverrides?: { aspect_ratio?: string },
) {
    const tempId = `temp-${Date.now()}`;
    let currentChatId: string | null = null;
    let isImageSession = false;

    update(state => {
        currentChatId = state.active_chat?.id || null;
        isImageSession = !currentChatId && (state.nav_context?.params?.is_image_session || false);
        const activeChat = state.active_chat || { id: '', messages: [], group_id: state.nav_context.params?.group_id };

        // Меняем предыдущие error на skipped
        const cleanedMessages = activeChat.messages.map(msg =>
            msg.status === 'error' ? { ...msg, status: 'skipped', error: undefined, image_error: undefined } : msg
        );

        const newMessage = {
            id: tempId,
            temp_id: tempId,
            role: 'user',
            content: '',
            status: 'pending',
            created_at: new Date().toISOString(),
            is_pending: true,
            is_audio: true,
            is_transcripted: false
        };

        return {
            ...state,
            active_chat: {
                ...activeChat,
                awaiting_response: true,
                last_error_reason: null,
                messages: [...cleanedMessages, newMessage]
            }
        };
    });

    const initData = (window as any).Telegram?.WebApp?.initData || '';
    const formData = new FormData();
    formData.append('audio', blob, 'voice.webm');
    if (currentChatId) formData.append('chat_id', currentChatId);
    formData.append('temp_id', tempId);
    if (!currentChatId && aiModelId) formData.append('ai_model_id', aiModelId);
    if (!currentChatId && imageAiModelId) formData.append('image_ai_model_id', imageAiModelId);
    if (imageOverrides) {
        formData.append('image_overrides[aspect_ratio]', imageOverrides.aspect_ratio);
    }
    if (!currentChatId && profileOverrides) {
        const OVERRIDE_KEYS = {
            temperature:        'temperature',
            topP:               'top_p',
            frequencyPenalty:   'frequency_penalty',
            presencePenalty:    'presence_penalty'
        };
        for (const [camel, snake] of Object.entries(OVERRIDE_KEYS)) {
            const v = profileOverrides[camel] ?? profileOverrides[snake];
            if (v === undefined || v === null || v === '') continue;
            formData.append(`profile_overrides[${snake}]`, String(v));
        }
    }
    formData.append('is_image_session', String(isImageSession));
    formData.append('duration_seconds', String(durationSeconds));

    fetch('/api/upload-audio', {
        method: 'POST',
        body: formData,
        headers: { 'Authorization': `Bearer ${initData}` }
    })
        .then(res => {
            if (!res.ok) throw new Error(`HTTP ${res.status}`);
            return res.json();
        })
        .then(payload => {
            // Успешная загрузка: обновляем сообщение реальным ID и контентом (транскрипцией)
            update(state => {
                if (!state.active_chat) return state;
                const messages = state.active_chat.messages.map(msg =>
                    msg.temp_id === tempId ? {
                        ...msg,
                        id: payload.message_id,
                        content: payload.content || msg.content,
                        is_transcripted: true,
                        is_pending: false,
                        status: 'completed'
                    } : msg
                );
                return {
                    ...state,
                    active_chat: {
                        ...state.active_chat,
                        id: payload.chat_id || state.active_chat.id,
                        messages
                    }
                };
            });
        })
        .catch(err => {
            console.error('[sendVoiceMessage] fetch failed:', err);
            update(state => {
                if (!state.active_chat) return state;
                const messages = state.active_chat.messages.map(msg =>
                    msg.temp_id === tempId ? {
                        ...msg,
                        is_transcripted: true,
                        is_pending: false,
                        status: 'error',
                        error: 'Ошибка загрузки аудио'
                    } : msg
                );
                return {
                    ...state,
                    active_chat: {
                        ...state.active_chat,
                        awaiting_response: false,
                        messages
                    }
                };
            });
        });
}

export function sendMessageWithImage(
    file: File,
    text: string,
    previewUrl: string,        // blob: URL для мгновенного показа
    imageWidth: number,
    imageHeight: number,
    aiModelId: string | null = null,
    imageAiModelId: string | null = null,
    profileOverrides?: any,
) {
    const tempId = `temp-${Date.now()}`;
    let currentChatId: string | null = null;
    let isImageSession = false;

    update(state => {
        currentChatId = state.active_chat?.id || null;
        isImageSession = !currentChatId && (state.nav_context?.params?.is_image_session || false);
        const activeChat = state.active_chat || { id: '', messages: [], group_id: state.nav_context.params?.group_id };

        // Как в sendMessage: прошлые ошибки → skipped
        const cleanedMessages = activeChat.messages.map(msg =>
            msg.status === 'error' ? { ...msg, status: 'skipped', error: undefined, image_error: undefined } : msg
        );

        const newMessage = {
            id: tempId,
            temp_id: tempId,
            role: 'user',
            content: text,
            status: 'pending' as const,
            created_at: new Date().toISOString(),
            is_pending: true,
            image_url: previewUrl,
            image_width: imageWidth,
            image_height: imageHeight,
        };

        return {
            ...state,
            active_chat: {
                ...activeChat,
                awaiting_response: true,
                last_error_reason: null,
                messages: [...cleanedMessages, newMessage],
            },
        };
    });

    const initData = (window as any).Telegram?.WebApp?.initData || '';
    const formData = new FormData();
    formData.append('image', file);
    formData.append('text', text);
    formData.append('temp_id', tempId);
    if (currentChatId) formData.append('chat_id', currentChatId);
    if (!currentChatId && aiModelId) formData.append('ai_model_id', aiModelId);
    if (!currentChatId && imageAiModelId) formData.append('image_ai_model_id', imageAiModelId);
    if (!currentChatId && profileOverrides) {
        const OVERRIDE_KEYS = {
            temperature: 'temperature',
            topP: 'top_p',
            frequencyPenalty: 'frequency_penalty',
            presencePenalty: 'presence_penalty',
        };
        for (const [camel, snake] of Object.entries(OVERRIDE_KEYS)) {
            const v = profileOverrides[camel] ?? profileOverrides[snake];
            if (v === undefined || v === null || v === '') continue;
            formData.append(`profile_overrides[${snake}]`, String(v));
        }
    }
    formData.append('is_image_session', String(isImageSession));

    // Контракт с бэком:
    //   200 → { message_id: number, chat_id: string, image_url: string, image_width?: number, image_height?: number }
    //   любой не-2xx → ошибка
    fetch('/api/upload-image', {
        method: 'POST',
        body: formData,
        headers: { 'Authorization': `Bearer ${initData}` },
    })
        .then(res => {
            if (!res.ok) throw new Error(`HTTP ${res.status}`);
            return res.json();
        })
        .then(payload => {
            update(state => {
                if (!state.active_chat) return state;
                const messages = state.active_chat.messages.map(msg =>
                    msg.temp_id === tempId ? {
                        ...msg,
                        id: payload.message_id,
                        is_pending: false,
                        status: 'completed' as const,
                        // Подменяем blob на серверный webp
                        image_url: payload.image_url || msg.image_url,
                        image_width: payload.image_width || msg.image_width,
                        image_height: payload.image_height || msg.image_height,
                    } : msg
                );
                return {
                    ...state,
                    active_chat: {
                        ...state.active_chat,
                        id: payload.chat_id || state.active_chat.id,
                        messages,
                    },
                };
            });

            // Как только сервер отдал URL — blob больше не нужен
            if (payload.image_url) {
                URL.revokeObjectURL(previewUrl);
            }
        })
        .catch(err => {
            console.error('[sendMessageWithImage] fetch failed:', err);
            update(state => {
                if (!state.active_chat) return state;
                const messages = state.active_chat.messages.map(msg =>
                    msg.temp_id === tempId ? {
                        ...msg,
                        is_pending: false,
                        status: 'error' as const,
                        error: 'Ошибка загрузки изображения',
                    } : msg
                );
                return {
                    ...state,
                    active_chat: {
                        ...state.active_chat,
                        awaiting_response: false,
                        messages,
                    },
                };
            });
        });
}

export function downloadOriginalImage(url: string, filename: string = 'generated-image.webp') {
    const initData = (window as any).Telegram?.WebApp?.initData || '';

    fetch(url, {
        headers: {
            'Authorization': `Bearer ${initData}`
        }
    })
        .then(async response => {
            if (!response.ok) throw new Error(`HTTP ${response.status}`);

            const blob = await response.blob();
            const blobUrl = window.URL.createObjectURL(blob);

            const a = document.createElement('a');
            a.href = blobUrl;
            a.download = filename;
            a.style.display = 'none';
            document.body.appendChild(a);
            a.click();
            document.body.removeChild(a);
            window.URL.revokeObjectURL(blobUrl);
        })
        .catch(error => {
            console.error('[downloadOriginalImage] failed:', error);
        });
}

export function sendImageToTelegram(imageUrl: string) {
    const initData = (window as any).Telegram?.WebApp?.initData || '';

    // Показываем нативный лоадер Telegram
    (window as any).Telegram?.WebApp?.HapticFeedback?.impactOccurred('medium');

    fetch('/api/images/send-to-telegram', {
        method: 'POST',
        headers: {
            'Authorization': `Bearer ${initData}`,
            'Content-Type': 'application/json'
        },
        body: JSON.stringify({ image_url: imageUrl })
    })
        .then(async response => {
            if (!response.ok) throw new Error(`HTTP ${response.status}`);

            const data = await response.json();
            console.log('[sendImageToTelegram] Success:', data);

            // Показываем нативное уведомление Telegram об успехе
            (window as any).Telegram?.WebApp?.showPopup({
                title: 'Готово!',
                message: 'Изображение отправлено вам в личные сообщения бота.',
                buttons: [{ type: 'ok' }]
            });
        })
        .catch(error => {
            console.error('[sendImageToTelegram] failed:', error);
            (window as any).Telegram?.WebApp?.showPopup({
                title: 'Ошибка',
                message: 'Не удалось отправить изображение. Попробуйте позже.',
                buttons: [{ type: 'ok' }]
            });
        });
}