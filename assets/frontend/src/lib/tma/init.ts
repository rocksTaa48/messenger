import WebApp from "@twa-dev/sdk";
import { writable } from "svelte/store";

export const tmaTheme = writable({
    isDark: false,
    ready: false,
});

function applyThemeVars(params: Record<string, string>) {
    const root = document.documentElement;
    // Сначала сбросим все наши переменные, чтобы не осталось «призраков» из прошлой темы
    for (let i = root.style.length - 1; i >= 0; i--) {
        const prop = root.style[i];
        if (prop.startsWith("--tg-theme-")) {
            root.style.removeProperty(prop);
        }
    }
    // Потом накатим свежие
    for (const [key, value] of Object.entries(params)) {
        root.style.setProperty(`--tg-theme-${key.replace(/_/g, "-")}`, value);
    }
}

export function initTMA() {
    if (typeof window === "undefined") return;

    const tg = WebApp;

    const updateUI = () => {
        console.log('[TMA] updateUI', {
            colorScheme: tg.colorScheme,
            bg: tg.themeParams?.bg_color,
        });
        const isDark = tg.colorScheme === "dark";

        // Класс dark для тех мест, где ещё пригодится dark: в Tailwind
        document.documentElement.classList.toggle("dark", isDark);

        // Красим системную шапку и фон
        tg.setHeaderColor("bg_color");
        tg.setBackgroundColor("bg_color");

        // Обновляем CSS-переменные из themeParams
        if (tg.themeParams) {
            applyThemeVars(tg.themeParams);
        }

        tmaTheme.set({ isDark, ready: true });
    };

    if (tg.initData) {
        tg.ready();
        tg.expand();
        updateUI();

        // При смене темы Telegram присылает событие
        tg.onEvent("themeChanged", () => {
            // themeParams уже обновились, перечитываем
            if (tg.themeParams) applyThemeVars(tg.themeParams);
            updateUI();
        });
    } else {
        // Фолбэк для браузера
        const mediaQuery = window.matchMedia("(prefers-color-scheme: dark)");
        const checkSystem = () => {
            const dark = mediaQuery.matches;
            document.documentElement.classList.toggle("dark", dark);
            tmaTheme.set({ isDark: dark, ready: true });
        };
        checkSystem();
        mediaQuery.addEventListener("change", checkSystem);
    }
}