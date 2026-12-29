import { writable } from 'svelte/store';
import type { Lang } from '../lib/i18n/dict';

// =======================================================================================================
// ------------------------------------------ Мультиязычность --------------------------------------------
// =======================================================================================================

const tgLang = (window as any).Telegram?.WebApp?.initDataUnsafe?.user?.language_code;
const initialLang: Lang = tgLang === 'ru' ? 'ru' : 'en';
export const lang = writable<Lang>(initialLang);