import type { Channel } from 'phoenix';
import { getState, send, update } from './core';

export function registerStreamingListeners(channel: Channel) {
    // ==========================================
    // [AI] Токены стриминга
    // ==========================================
    channel.on('ai:token', (payload: { chat_id: string; token: string; ai_model_id: string; client_msg_id?: string }) => {
        update(state => {
            if (!state.active_chat || String(state.active_chat.id) !== String(payload.chat_id)) return state;

            const messages = [...state.active_chat.messages];
            const lastMsg = messages[messages.length - 1];

            if (lastMsg && lastMsg.role === 'assistant' && lastMsg.status === 'aborted') return state;

            if (lastMsg && lastMsg.role === 'assistant') {
                lastMsg.content = (lastMsg.content || '') + (payload.token || '');
                lastMsg.is_streaming = true;
                lastMsg.status = 'pending';
            } else {
                messages.push({
                    id: -Date.now(),
                    role: 'assistant',
                    ai_model_id: payload.ai_model_id || '',
                    content: payload.token || '',
                    status: 'pending',
                    created_at: new Date().toISOString(),
                    is_streaming: true,
                });
            }

            return { ...state, active_chat: { ...state.active_chat, awaiting_response: false, messages } };
        });
    });

    // ==========================================
    // [AI] Завершение стриминга
    // ==========================================
    channel.on('ai:stream_done', (payload: {
        chat_id: string; client_msg_id?: string; message_id?: number; content?: string;
        ai_model_id?: string; last_message?: string; status?: string; is_aborted?: boolean;
    }) => {
        update(state => {
            const targetId = String(payload.chat_id);
            const chats_list = state.chats_list.map(chat =>
                chat && String(chat.id) === targetId ? { ...chat, last_message: payload.last_message ?? chat.last_message } : chat
            );

            let active_chat = state.active_chat;
            if (active_chat && (String(active_chat.id || '') === targetId || String(active_chat.id || '') === '')) {
                const messages = [...active_chat.messages];
                let targetIdx = messages.findIndex(m => m.role === 'assistant' && m.is_streaming);

                if (targetIdx === -1) {
                    for (let i = messages.length - 1; i >= 0; i--) {
                        if (messages[i].role === 'assistant') { targetIdx = i; break; }
                    }
                }

                const finalStatus = payload.is_aborted ? 'aborted' : (payload.status === 'aborted_empty' ? 'aborted' : 'completed');

                if (targetIdx >= 0) {
                    messages[targetIdx] = {
                        ...messages[targetIdx],
                        id: payload.message_id || messages[targetIdx].id,
                        content: payload.content ?? messages[targetIdx].content,
                        ai_model_id: payload.ai_model_id || messages[targetIdx].ai_model_id,
                        status: finalStatus,
                        is_streaming: false,
                        is_aborted: payload.is_aborted || false,
                    };
                } else if (payload.content || payload.message_id) {
                    messages.push({
                        id: payload.message_id || -Date.now(),
                        role: 'assistant',
                        ai_model_id: payload.ai_model_id || '',
                        content: payload.content || '',
                        status: finalStatus,
                        created_at: new Date().toISOString(),
                        is_streaming: false,
                        is_aborted: payload.is_aborted || false,
                    });
                }

                active_chat = { ...active_chat, id: payload.chat_id, awaiting_response: false, last_error_reason: null, messages };
            }
            return { ...state, chats_list, active_chat };
        });
    });

    // ==========================================
    // [AI] Ошибка стриминга (Текст)
    // ==========================================
    channel.on('ai:stream_error', (payload: { chat_id: string; request_id?: string; reason: string }) => {
        update(state => {
            if (!state.active_chat || String(state.active_chat.id) !== String(payload.chat_id)) return state;

            const msgs = [...state.active_chat.messages];
            // Ищем сообщение пользователя по request_id или берем последнее
            const userIdx = payload.request_id
                ? msgs.findIndex(m => String(m.id) === String(payload.request_id) && m.role === 'user')
                : msgs.findLastIndex(m => m.role === 'user');

            if (userIdx >= 0) {
                // Ставим статус ошибки на сообщение пользователя
                msgs[userIdx] = { ...msgs[userIdx], status: 'error', error: payload.reason };
                // Обрезаем все неполные сообщения ассистента после него
                const cleaned = msgs.slice(0, userIdx + 1);

                return {
                    ...state,
                    active_chat: { ...state.active_chat, awaiting_response: false, last_error_reason: payload.reason, messages: cleaned },
                };
            }

            return { ...state, active_chat: { ...state.active_chat, awaiting_response: false, last_error_reason: payload.reason } };
        });
    });

    // ==========================================
    // [AI] Ошибка оркестратора
    // ==========================================
    channel.on('ai:orchestrator_error', (payload: { chat_id?: string | number | null; request_id?: string; reason: string }) => {
        update(state => {
            let active_chat = state.active_chat;
            if (!active_chat) return state;

            if (payload.chat_id != null) {
                const targetId = String(payload.chat_id);
                const activeId = String(active_chat.id || '');
                if (activeId !== targetId && activeId !== '') return state;
            }

            const msgs = [...active_chat.messages];
            const userIdx = payload.request_id
                ? msgs.findIndex(m => String(m.id) === String(payload.request_id) && m.role === 'user')
                : msgs.findLastIndex(m => m.role === 'user');

            if (userIdx >= 0) {
                msgs[userIdx] = { ...msgs[userIdx], status: 'error', error: payload.reason };
                const cleaned = msgs.slice(0, userIdx + 1); // Убираем скелетон ассистента

                active_chat = {
                    ...active_chat,
                    id: active_chat.id || (payload.chat_id != null ? String(payload.chat_id) : active_chat.id),
                    awaiting_response: false,
                    last_error_reason: payload.reason,
                    messages: cleaned,
                };
            } else {
                active_chat = { ...active_chat, awaiting_response: false, last_error_reason: payload.reason };
            }

            return { ...state, active_chat };
        });
    });

    // ==========================================
    // [AI] Оркестратор успешно создал промпт
    // ==========================================
    channel.on('ai:orchestrator_done', (payload: { chat_id: string | number; message_id: number; ai_model_id?: string }) => {
        update(state => {
            const targetChatId = String(payload.chat_id);
            const chats_list = state.chats_list.map(chat =>
                chat && String(chat.id) === targetChatId ? { ...chat, last_message: '[image]' } : chat
            );

            let active_chat = state.active_chat;
            if (!active_chat || (String(active_chat.id || '') !== targetChatId && String(active_chat.id || '') !== '')) {
                return { ...state, chats_list };
            }

            const messages = [...active_chat.messages];
            const existingIdx = messages.findIndex(m => String(m.id) === String(payload.message_id));

            const messageEntry = {
                id: payload.message_id,
                role: 'assistant',
                content: '',
                status: 'pending', // Статус из БД
                created_at: new Date().toISOString(),
                ai_model_id: payload.ai_model_id || active_chat.ai_model_id,
                is_pending: true,  // Для скелетона
                is_image_session: true,
            };

            if (existingIdx >= 0) {
                messages[existingIdx] = { ...messages[existingIdx], ...messageEntry };
            } else {
                messages.push(messageEntry as any);
            }

            active_chat = {
                ...active_chat,
                id: payload.chat_id as string,
                awaiting_response: true,
                last_error_reason: null,
                messages,
            };

            return { ...state, chats_list, active_chat };
        });
    });

    // ==========================================
    // [AI] Успешная генерация изображения
    // ==========================================
    channel.on('ai:image_done', (payload: {
        chat_id: string | number; message_id: number; image_url: string;
        media_type?: string; image_width?: number; image_height?: number;
        image_ai_model_id?: string | number;
    }) => {
        update(state => {
            const targetChatId = String(payload.chat_id);
            const chats_list = state.chats_list.map(chat =>
                chat && String(chat.id) === targetChatId ? { ...chat, last_message: '[image]' } : chat
            );

            let active_chat = state.active_chat;
            if (!active_chat || (String(active_chat.id || '') !== targetChatId && String(active_chat.id || '') !== '')) {
                return { ...state, chats_list };
            }

            const messages = active_chat.messages.map(m =>
                String(m.id) === String(payload.message_id)
                    ? {
                        ...m,
                        status: 'completed',
                        image_url: payload.image_url,
                        image_media_type: payload.media_type || 'image/png',
                        image_width: payload.image_width,
                        image_height: payload.image_height,
                        image_ai_model_id: payload.image_ai_model_id,
                        image_error: undefined,
                        error: undefined,
                        is_pending: false,
                    }
                    : m
            );

            active_chat = { ...active_chat, awaiting_response: false, last_error_reason: null, messages };
            return { ...state, chats_list, active_chat };
        });
    });

    // ==========================================
    // [AI] Ошибка генерации изображения
    // ==========================================
    channel.on('ai:image_error', (payload: { chat_id?: string | number | null; message_id: number; reason: string }) => {
        update(state => {
            let active_chat = state.active_chat;
            if (!active_chat) return state;

            const msgs = active_chat.messages.map(m => {
                if (String(m.id) === String(payload.message_id)) {
                    // Ставим статус ошибки на сообщение ассистента (оркестратора)
                    return {
                        ...m,
                        status: 'error',
                        error: payload.reason,
                        image_error: payload.reason,
                        is_pending: false
                    };
                }
                return m;
            });

            active_chat = {
                ...active_chat,
                awaiting_response: false,
                last_error_reason: payload.reason,
                messages: msgs,
            };

            return { ...state, active_chat };
        });
    });
}

// ============================================================================
// ДЕЙСТВИЯ СТРИМИНГА
// ============================================================================

export function stopGeneration(chat_id: string) {
    update(state => {
        if (!state.active_chat || String(state.active_chat.id) !== String(chat_id)) return state;

        const hasContent = state.active_chat.messages.some(m => m.role === 'assistant' && m.is_streaming && (m.content || '').length > 0);
        const messages = state.active_chat.messages.map(msg =>
            msg.role === 'assistant' && msg.is_streaming ? { ...msg, is_streaming: false, is_aborted: true } : msg
        );

        return {
            ...state,
            active_chat: { ...state.active_chat, awaiting_response: false, last_error_reason: hasContent ? null : 'aborted_empty', messages },
        };
    });
    send('chat:click_stop_streaming', { chat_id });
}

export function retryLastMessage(message_id: string | number) {
    const state = getState();
    const chat = state.active_chat;
    if (!chat || chat.awaiting_response) return;

    // Визуально возвращаем сообщение в состояние "pending"
    update(s => {
        if (!s.active_chat) return s;
        const msgs = [...s.active_chat.messages];
        const idx = msgs.findIndex(m => String(m.id) === String(message_id));

        if (idx >= 0) {
            msgs[idx] = {
                ...msgs[idx],
                status: 'pending',
                error: undefined,
                image_error: undefined,
                is_pending: msgs[idx].role === 'assistant'
            };
        }

        return {
            ...s,
            active_chat: {
                ...s.active_chat,
                awaiting_response: true,
                last_error_reason: null,
                messages: msgs
            }
        };
    });

    // Шлем на бэк message_id.
    const push = send('chat:click_retry_message', {
        chat_id: chat.id,
        message_id: String(message_id)
    });

    push?.receive('error', () => {
        update(s => s.active_chat ? {
            ...s,
            active_chat: { ...s.active_chat, awaiting_response: false, last_error_reason: 'push_error' }
        } : s);
    });
}