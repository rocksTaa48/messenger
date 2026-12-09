import { writable } from 'svelte/store';

const STORAGE_KEY = 'tma_dismissed_hints';

// Читаем уже закрытые подсказки при старте
function getInitialHints(): Record<string, boolean> {
    if (typeof window === 'undefined') return {};
    try {
        const saved = localStorage.getItem(STORAGE_KEY);
        return saved ? JSON.parse(saved) : {};
    } catch {
        return {};
    }
}

function createHintsStore() {
    const { subscribe, update } = writable<Record<string, boolean>>(getInitialHints());

    return {
        subscribe,
        // Метод для закрытия конкретной подсказки по её уникальному ключу
        dismiss: (hintId: string) => {
            update((state) => {
                const nextState = { ...state, [hintId]: true };
                try {
                    localStorage.setItem(STORAGE_KEY, JSON.stringify(nextState));
                } catch (e) {
                    console.warn('Не удалось сохранить состояние подсказки', e);
                }
                return nextState;
            });
        },
        // Удобно для разработки: сбросить все подсказки, чтобы потестировать заново
        resetAll: () => {
            localStorage.removeItem(STORAGE_KEY);
            update(() => ({}));
        }
    };
}

export const dismissedHints = createHintsStore();
