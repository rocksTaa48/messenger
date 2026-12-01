export interface ImageOverviewDetail {
    rect: DOMRect;
    node: HTMLElement;
}

export interface ImageOverviewConfig {
    duration?: number;
    onOpen: (detail: ImageOverviewDetail) => void;
    onClose: () => void;
}

export function imageOverview(node: HTMLElement, config: ImageOverviewConfig) {
    let { duration = 350, onOpen, onClose } = config;
    let pressTimer: number;
    let isOverviewActive = false;
    let startX = 0;
    let startY = 0;

    function startPress(event: PointerEvent) {
        if (event.button !== 0 && event.pointerType !== 'touch') return;

        isOverviewActive = false;
        startX = event.clientX;
        startY = event.clientY;

        pressTimer = window.setTimeout(() => {
            isOverviewActive = true;

            if (window.Telegram?.WebApp?.HapticFeedback) {
                window.Telegram.WebApp.HapticFeedback.impactOccurred('medium');
            }

            onOpen({
                rect: node.getBoundingClientRect(),
                node
            });
        }, duration);
    }

    function endPress(event?: PointerEvent) {
        if (pressTimer) {
            clearTimeout(pressTimer);
        }

        if (isOverviewActive) {
            if (event) {
                event.preventDefault();
                event.stopPropagation();
            }
            isOverviewActive = false;
            onClose();
        }
    }

    function movePress(event: PointerEvent) {
        if (isOverviewActive) return;

        const moveX = Math.abs(event.clientX - startX);
        const moveY = Math.abs(event.clientY - startY);

        if (moveX > 10 || moveY > 10) {
            clearTimeout(pressTimer);
        }
    }

    function preventContextMenu(e: Event) {
        e.preventDefault();
    }

    node.addEventListener('pointerdown', startPress);
    node.addEventListener('pointerup', endPress);
    node.addEventListener('pointercancel', endPress);
    node.addEventListener('pointermove', movePress);
    node.addEventListener('contextmenu', preventContextMenu);

    return {
        update(newConfig: ImageOverviewConfig) {
            duration = newConfig.duration ?? 350;
            onOpen = newConfig.onOpen;
            onClose = newConfig.onClose;
        },
        destroy() {
            clearTimeout(pressTimer);
            node.removeEventListener('pointerdown', startPress);
            node.removeEventListener('pointerup', endPress);
            node.removeEventListener('pointercancel', endPress);
            node.removeEventListener('pointermove', movePress);
            node.removeEventListener('contextmenu', preventContextMenu);
        }
    };
}
