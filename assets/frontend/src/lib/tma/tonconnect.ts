import { TonConnectUI } from '@tonconnect/ui';
import { beginCell, toNano } from '@ton/core';

const MANIFEST_URL = 'https://62.133.62.80.sslip.io/tonconnect-manifest.json';
const USDT_MASTER = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
const RECIPIENT = 'UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx';
const USDT_DECIMALS = 6;

let tonConnectUI: TonConnectUI | null = null;

export function getTonConnectUI(): TonConnectUI {
    if (!tonConnectUI) {
        tonConnectUI = new TonConnectUI({ manifestUrl: MANIFEST_URL });
    }
    return tonConnectUI;
}

async function ensureConnected(ui: TonConnectUI): Promise<void> {
    await ui.connectionRestored;
    if (ui.connected) return;

    ui.openModal();

    return new Promise<void>((resolve, reject) => {
        let settled = false;
        let unsub: (() => void) | null = null;

        const done = (err?: Error) => {
            if (settled) return;
            settled = true;
            clearTimeout(timeout);
            clearInterval(modalCheck);
            try { unsub?.(); } catch {}
            err ? reject(err) : resolve();
        };

        const timeout = setTimeout(() => done(new Error('Таймаут подключения кошелька')), 60_000);

        const modalCheck = setInterval(() => {
            if (settled) { clearInterval(modalCheck); return; }
            const modalOpen = (ui as any).modal?.isOpen;
            if (modalOpen === false && !ui.connected) {
                done(new Error('Окно подключения закрыто без выбора кошелька'));
            }
        }, 500);

        unsub = ui.onStatusChange((wallet) => {
            if (wallet?.account?.address) done();
        });
    });
}

export async function payWithTonConnect(amountUsdt: number, orderId: string) {
    if (!Number.isFinite(amountUsdt) || amountUsdt <= 0) {
        throw new Error('Некорректная сумма');
    }

    const ui = getTonConnectUI();
    await ensureConnected(ui);

    const amountAtomic = BigInt(Math.round(amountUsdt * 10 ** USDT_DECIMALS));

    // Комментарий с orderId — кладём в forward_payload
    const forwardPayload = beginCell()
        .storeUint(0, 32)
        .storeStringTail(orderId)
        .endCell()
        .toBoc()
        .toString('base64');

    // Structured item: кошелёк сам разрешит jetton-кошелёк пользователя
    // и построит TEP-74 transfer body
    return await ui.sendTransaction({
        validUntil: Math.floor(Date.now() / 1000) + 600,
        network: '-239', // mainnet
        items: [{
            type: 'jetton',
            master: USDT_MASTER,
            destination: RECIPIENT,
            amount: amountAtomic.toString(),
            forwardPayload,
            forwardAmount: '1',
            attachAmount: toNano('0.05').toString(), // газ на выполнение
        }],
    });
}