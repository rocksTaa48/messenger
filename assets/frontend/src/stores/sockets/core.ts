import { writable, get } from 'svelte/store';
import { Socket, Channel } from 'phoenix';
import type { AppState } from './types';
import { initialValue } from './types';
export const store = writable<AppState>(initialValue);
export const { subscribe, update } = store;

export function getState(): AppState {
    return get(store);
}

let socket: Socket | null = null;
let channel: Channel | null = null;

export function send(event: string, payload: object = {}) {
    if (channel) {
        return channel.push(event, payload);
    }
    console.warn(`Не могу отправить ${event}, канал еще не готов.`);
    return null;
}

export type ChannelListenerRegistrar = (channel: Channel) => void;






// =======================================================================================================
// ---------------------------------------------- Подключение --------------------------------------------
// =======================================================================================================

// Сколько connected должен продержаться, чтобы мы в него поверили
const STABLE_CONNECTED_MS = 2500;

// --------------------------------------- Модульные таймеры ---------------------------------------------
let connectedTimer: ReturnType<typeof setTimeout> | null = null;

function clearConnectedTimer() {
    if (connectedTimer) {
        clearTimeout(connectedTimer);
        connectedTimer = null;
    }
}

// ------------------ Применяем данные, а статус connected ставим с задержкой на стабильность ------------
function applyServerStateAndScheduleConnected(
    serverState: Partial<Omit<AppState, 'nav_context' | 'nav_history' | 'status'>> & { user?: any }
) {
    update(state => {
        // Если пришло обновление пользователя, мерджим его внутрь state.user
        if (serverState.user && state.user) {
            const { user: serverUser, ...restState } = serverState;
            return {
                ...state,
                ...restState,
                user: { ...state.user, ...serverUser }
            };
        }
        return { ...state, ...serverState };
    });

    clearConnectedTimer();
    connectedTimer = setTimeout(() => {
        connectedTimer = null;
        if (!socket?.isConnected()) return;
        update(state => ({ ...state, status: 'connected' }));
    }, STABLE_CONNECTED_MS);
}

export function initSession(initData: string, registerListeners: ChannelListenerRegistrar) {
    if (socket) return;

    socket = new Socket('/socket', {
        params: { initData },
        reconnectAfterMs: (tries) => [1000, 2000, 5000, 10000, 30000][tries - 1] || 30000,
        timeout: 10000,
        heartbeatIntervalMs: 5000,
    });

    socket.onOpen(() => {
        // транспорт поднялся, выжидаем проверку на стабильный connected.
        // Статус ставить будем когда дождёмся sync/join и grace-периода.
        // Одновременно предупредим возможный "залипший" error.
        update(state => state.status === 'error'
            ? { ...state, status: 'connecting' }
            : state);
    });

    socket.onClose(() => {
        clearConnectedTimer();                     // <- отменяем отложенный connected
        update(state => ({ ...state, status: 'connecting' }));
    });

    socket.onError(() => {
        clearConnectedTimer();
        update(state => ({ ...state, status: 'error' }));
    });

    socket.connect();

    channel = socket.channel('session:lobby', () => {
        return { nav_context: get(store).nav_context };
    });

    // Сервер может пушить sync -> данные применяем сразу, а статус по grace
    channel.on('sync', (serverState) => {
        applyServerStateAndScheduleConnected(serverState);
    });

    // Канал умер / отвалился иначе status останется "connected" при мёртвом канале
    channel.onError(() => {
        clearConnectedTimer();
        update(state => ({ ...state, status: 'error' }));
    });
    channel.onClose(() => {
        clearConnectedTimer();
        update(state => ({ ...state, status: 'connecting' }));
    });

    channel.join()
        .receive('ok', (initialServerState) => {
            console.log('Авторизация и восстановление сессии в Elixir успешны!');
            // На реконнекте колбэк тоже отработает! Поэтому используем ту же функцию которая не ставит "connected" сразу.
            applyServerStateAndScheduleConnected(initialServerState);
        })
        .receive('error', () => {
            clearConnectedTimer();
            update(state => ({ ...state, status: 'error' }));
        });

    registerListeners(channel);
}