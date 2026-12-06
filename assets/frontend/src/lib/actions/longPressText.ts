export interface LongPressTextDetail {
    text: string;
}

export interface LongPressTextParams {
    text: string;
    onOpen: (detail: LongPressTextDetail) => void;
    delay?: number;
}

const DEFAULT_DELAY = 500;
const MOVE_THRESHOLD = 10;

// Игнорируем long press по интерактивным элементам и по существующим copy-кнопкам
const INTERACTIVE_SELECTOR =
    'a, button, input, textarea, select, [data-copy-code], [data-no-longpress]';

export function longPressText(node: HTMLElement, initialParams: LongPressTextParams) {
    let params = initialParams;
    let timer: ReturnType<typeof setTimeout> | null = null;
    let startX = 0;
    let startY = 0;
    let triggered = false;
    let clickSuppressor: ((e: Event) => void) | null = null;

    function clearTimer() {
        if (timer) {
            clearTimeout(timer);
            timer = null;
        }
    }

    function detachSuppressor() {
        if (clickSuppressor) {
            node.removeEventListener('click', clickSuppressor, true);
            clickSuppressor = null;
        }
    }

    // Гасим клик, который iOS/браузер шлёт сразу после отпускания пальца
    function suppressNextClick() {
        detachSuppressor();
        clickSuppressor = (e: Event) => {
            e.stopPropagation();
            e.preventDefault();
            detachSuppressor();
        };
        node.addEventListener('click', clickSuppressor, true);
        setTimeout(detachSuppressor, 400);
    }

    function onPointerDown(e: PointerEvent) {
        if (e.pointerType === 'mouse' && e.button !== 0) return;

        const target = e.target as HTMLElement | null;
        if (target && target.closest(INTERACTIVE_SELECTOR)) return;

        startX = e.clientX;
        startY = e.clientY;
        triggered = false;

        clearTimer();
        timer = setTimeout(() => {
            triggered = true;
            suppressNextClick();

            (window as any).Telegram?.WebApp?.HapticFeedback?.impactOccurred?.('medium');

            params.onOpen({ text: params.text });
        }, params.delay ?? DEFAULT_DELAY);
    }

    function onPointerMove(e: PointerEvent) {
        if (!timer) return;
        const dx = Math.abs(e.clientX - startX);
        const dy = Math.abs(e.clientY - startY);
        if (dx > MOVE_THRESHOLD || dy > MOVE_THRESHOLD) clearTimer();
    }

    function onPointerUp() {
        clearTimer();
    }

    function onPointerCancel() {
        clearTimer();
    }

    function onContextMenu(e: Event) {
        if (triggered) {
            e.preventDefault();
            triggered = false;
        }
    }

    node.addEventListener('pointerdown', onPointerDown);
    node.addEventListener('pointermove', onPointerMove);
    node.addEventListener('pointerup', onPointerUp);
    node.addEventListener('pointercancel', onPointerCancel);
    node.addEventListener('contextmenu', onContextMenu);

    return {
        update(next: LongPressTextParams) {
            params = next;
        },
        destroy() {
            clearTimer();
            detachSuppressor();
            node.removeEventListener('pointerdown', onPointerDown);
            node.removeEventListener('pointermove', onPointerMove);
            node.removeEventListener('pointerup', onPointerUp);
            node.removeEventListener('pointercancel', onPointerCancel);
            node.removeEventListener('contextmenu', onContextMenu);
        },
    };
}