import { writable } from 'svelte/store';

export const WALLPAPERS = [
    { id: 'mesh',     label: 'Mesh' },
    { id: 'aurora',   label: 'Aurora' },
    { id: 'sunset',   label: 'Sunset' },
    { id: 'cyber',    label: 'Cyberpunk' },
    { id: 'forest',   label: 'Forest' },
    { id: 'amethyst', label: 'Amethyst' },
    { id: 'magma',    label: 'Magma' },
    { id: 'ocean',    label: 'Ocean' },
    { id: 'gold',     label: 'Gold' },
    { id: 'none',     label: 'None' },
] as const;

export type WallpaperId = typeof WALLPAPERS[number]['id'];

const KEY = 'chat_wallpaper_id';
const DEFAULT: WallpaperId = 'mesh';

function load(): WallpaperId {
    if (typeof localStorage === 'undefined') return DEFAULT;
    const saved = localStorage.getItem(KEY) as WallpaperId | null;
    return saved && WALLPAPERS.some(w => w.id === saved) ? saved : DEFAULT;
}

function createWallpaperStore() {
    const { subscribe, set } = writable<WallpaperId>(load());
    return {
        subscribe,
        set: (id: WallpaperId) => {
            try { localStorage.setItem(KEY, id); } catch {}
            set(id);
        },
    };
}

export const wallpaper = createWallpaperStore();
