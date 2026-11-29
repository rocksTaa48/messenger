import WebApp from '@twa-dev/sdk';

type ChatId = string | number | null | undefined;

export interface DraftManagerOptions {
    /** Как достать id активного чата (null → "draft:new") */
    getChatId: () => ChatId;
    /** Текущий текст инпута */
    getText: () => string;
    /** Установить текст инпута (при загрузке черновика) */
    setText: (text: string) => void;
    /** Вызвать после загрузки черновика (например, autoGrow) */
    afterLoad?: () => void | Promise<void>;
    /** Дебаунс сохранения, мс. По умолчанию 300 */
    debounceMs?: number;
}

export interface DraftManager {
    /** Вызывать реактивно: $: drafts.syncForChat($appState.active_chat?.id ?? null) */
    syncForChat: (chatId: ChatId) => void;
    /** Вызывать в on:input textarea */
    scheduleSave: () => void;
    /** Вызывать при отправке сообщения */
    clear: () => void;
    /** Вызывать в onDestroy для финального флаша */
    flush: () => void;
}

const DEFAULT_DEBOUNCE_MS = 300;

function draftKey(chatId: ChatId): string {
    return `draft:${chatId ?? 'new'}`;
}

function getCloudStorage(): any | null {
    try {
        const cs = (WebApp as any)?.CloudStorage;
        if (cs && typeof cs.getItem === 'function' && typeof cs.setItem === 'function') {
            return cs;
        }
    } catch { /* not supported */ }
    return null;
}

function localGet(key: string): string | null {
    try { return localStorage.getItem(key); } catch { return null; }
}

function storageGet(key: string): Promise<string | null> {
    const cloud = getCloudStorage();
    if (!cloud) return Promise.resolve(localGet(key));
    return new Promise((resolve) => {
        try {
            cloud.getItem(key, (err: any, val: string | null) => {
                if (err || val === null || val === undefined) resolve(localGet(key));
                else resolve(val);
            });
        } catch {
            resolve(localGet(key));
        }
    });
}

function storageSet(key: string, value: string): void {
    try { localStorage.setItem(key, value); } catch {}
    const cloud = getCloudStorage();
    if (cloud) { try { cloud.setItem(key, value, () => {}); } catch {} }
}

function storageRemove(key: string): void {
    try { localStorage.removeItem(key); } catch {}
    const cloud = getCloudStorage();
    if (cloud) { try { cloud.removeItem(key, () => {}); } catch {} }
}

export function createDraftManager(opts: DraftManagerOptions): DraftManager {
    const debounceMs = opts.debounceMs ?? DEFAULT_DEBOUNCE_MS;
    const { getChatId, getText, setText, afterLoad } = opts;

    let currentKey = draftKey(getChatId());
    let previousKey: string | null = null;
    let loadedKey: string | null = null;
    let loadedValue = '';
    let saveTimer: ReturnType<typeof setTimeout> | null = null;

    function persistIfDirty(key: string, value: string, prevValue: string) {
        if (value === prevValue) return;
        if (value) storageSet(key, value);
        else storageRemove(key);
    }

    async function loadFor(key: string): Promise<void> {
        const value = await storageGet(key);
        if (key !== currentKey) return; // чат сменился пока грузились

        const textNow = getText();
        if (textNow !== '') {
            // Пользователь уже печатает — не перетираем его ввод
            loadedKey = key;
            loadedValue = textNow;
            storageSet(key, textNow);
            return;
        }

        setText(value ?? '');
        loadedKey = key;
        loadedValue = value ?? '';
        if (afterLoad) {
            try { await afterLoad(); } catch {}
        }
    }

    function syncForChat(chatId: ChatId): void {
        const newKey = draftKey(chatId);
        if (newKey === previousKey) return;

        const oldKey = previousKey;
        previousKey = newKey;
        currentKey = newKey;

        // 1. Сохраняем черновик уходящего чата
        if (oldKey && loadedKey === oldKey) {
            persistIfDirty(oldKey, getText(), loadedValue);
        }

        // 2. Сбрасываем состояние
        if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; }
        loadedKey = null;
        loadedValue = '';

        // 3. Грузим черновик нового чата
        loadFor(newKey);
    }

    function scheduleSave(): void {
        if (saveTimer) clearTimeout(saveTimer);
        saveTimer = setTimeout(() => {
            saveTimer = null;
            if (!currentKey || loadedKey !== currentKey) return;
            const text = getText();
            persistIfDirty(currentKey, text, loadedValue);
            loadedValue = text;
        }, debounceMs);
    }

    function clear(): void {
        if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; }
        if (currentKey && loadedKey === currentKey) {
            storageRemove(currentKey);
            loadedValue = '';
        }
    }

    function flush(): void {
        if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; }
        if (loadedKey && currentKey && loadedKey === currentKey) {
            const text = getText();
            persistIfDirty(currentKey, text, loadedValue);
            loadedValue = text;
        }
    }

    return { syncForChat, scheduleSave, clear, flush };
}