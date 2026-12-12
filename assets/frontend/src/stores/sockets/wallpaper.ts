import { writable, get } from 'svelte/store';

export const WALLPAPERS = [
    { id: 'mesh',     label: 'Mesh'     },
    { id: 'aurora',   label: 'Aurora'   },
    { id: 'cyber',    label: 'Cyber'    },
    { id: 'amethyst', label: 'Amethyst' },
    { id: 'gray',     label: 'Gray'     },
    { id: 'sakura',   label: 'Sakura'   },
    { id: 'mint',     label: 'Mint'     },
    { id: 'lavender', label: 'Lavender' },
] as const;

export type WallpaperId = typeof WALLPAPERS[number]['id'];

const KEY = 'chat_wallpaper_id';
const DEFAULTS: Record<'dark' | 'light', WallpaperId> = {
    dark:  'mesh',
    light: 'gray',
};

function guessInitial(): WallpaperId {
    if (typeof window === 'undefined' || !window.matchMedia) return DEFAULTS.dark;
    return window.matchMedia('(prefers-color-scheme: dark)').matches
        ? DEFAULTS.dark
        : DEFAULTS.light;
}

function load(): WallpaperId {
    if (typeof localStorage === 'undefined') return guessInitial();
    const saved = localStorage.getItem(KEY) as WallpaperId | null;
    if (saved && WALLPAPERS.some(w => w.id === saved)) return saved;
    return guessInitial();
}

/** dark/light по яркости hex-цвета. null = невалидный */
function isDarkFromHex(hex: string): boolean | null {
    const m = hex.match(/^#([0-9a-fA-F]{6})$/);
    if (!m) return null;
    const n = parseInt(m[1], 16);
    const r = (n >> 16) & 0xff;
    const g = (n >> 8)  & 0xff;
    const b =  n        & 0xff;
    return (0.299 * r + 0.587 * g + 0.114 * b) / 255 < 0.5;
}

function createWallpaperStore() {
    const store = writable<WallpaperId>(load());

    function set(id: WallpaperId) {
        try { localStorage.setItem(KEY, id); } catch {}
        store.set(id);
    }

    if (typeof window === 'undefined') {
        return { subscribe: store.subscribe, set };
    }

    let prevIsDark: boolean | null = null;

    function check(reason: string) {
        const raw = getComputedStyle(document.documentElement)
            .getPropertyValue('--tg-theme-bg-color')
            .trim();

        if (!raw) {
            console.log(`[wallpaper] ${reason}: --tg-theme-bg-color empty, skip`);
            return;
        }

        const isDark = isDarkFromHex(raw);
        if (isDark === null) {
            console.log(`[wallpaper] ${reason}: bad color "${raw}", skip`);
            return;
        }

        console.log(`[wallpaper] ${reason}`, { bg: raw, isDark, prevIsDark });

        if (prevIsDark === null) {
            prevIsDark = isDark;
            return;
        }

        if (prevIsDark !== isDark) {
            prevIsDark = isDark;
            const def = isDark ? DEFAULTS.dark : DEFAULTS.light;
            console.log(`[wallpaper] THEME FLIPPED → reset to "${def}"`);
            set(def);
        }
    }

    // 1) Первичное считывание после того, как init.ts записал переменные
    setTimeout(() => check('init'), 50);

    // 2) Слушаем изменения style/class на <html>.
    //    init.ts пишет --tg-theme-* через setProperty → сработает гарантированно.
    const observer = new MutationObserver(() => check('mutation'));
    observer.observe(document.documentElement, {
        attributes: true,
        attributeFilter: ['style', 'class'],
    });

    return { subscribe: store.subscribe, set };
}

export const wallpaper = createWallpaperStore();
export { get };