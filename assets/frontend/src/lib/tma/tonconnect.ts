import { TonConnectUI } from '@tonconnect/ui';
import { beginCell, toNano, Address } from '@ton/core';

const MANIFEST_URL = "https://62.133.62.80.sslip.io/tonconnect-manifest.json";
const RECIPIENT_ADDR = "UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx";
const USDT_MASTER_ADDRESS = "EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs";

let tonConnectUI: TonConnectUI | null = null;

export function getTonConnectUI(): TonConnectUI {
    if (!tonConnectUI) {
        tonConnectUI = new TonConnectUI({ manifestUrl: MANIFEST_URL });

        const tg = (window as any).Telegram?.WebApp;
        if (tg?.colorScheme) {
            tonConnectUI.uiOptions = {
                uiPreferences: { theme: tg.colorScheme === 'dark' ? 'DARK' : 'LIGHT' }
            };
        }
    }
    return tonConnectUI;
}

async function ensureConnected(ui: TonConnectUI): Promise<string> {
    if (ui.connected && ui.account) {
        return ui.account.address;
    }

    await ui.openModal();

    if (ui.connected && ui.account) {
        return ui.account.address;
    }

    throw new Error('Connection cancelled by user');
}

export async function payWithTonConnect(amountUsdt: number) {
    const ui = getTonConnectUI();
    const userAddress = await ensureConnected(ui);

    const amountNano = BigInt(Math.round(amountUsdt * 1_000_000));
    const recipientAddr = Address.parse(RECIPIENT_ADDR);
    const userAddr = Address.parse(userAddress);

    const body = beginCell()
        .storeUint(0xf8a7ea5, 32)
        .storeUint(0, 64)
        .storeCoins(amountNano)
        .storeAddress(recipientAddr)
        .storeAddress(userAddr)
        .storeBit(0)
        .storeCoins(toNano('0.05'))
        .storeBit(0)
        .endCell();

    const transaction = {
        validUntil: Math.floor(Date.now() / 1000) + 300,
        messages: [
            {
                address: USDT_MASTER_ADDRESS,
                amount: toNano('0.15').toString(),
                payload: body.toBoc().toString('base64'),
            }
        ]
    };

    return await ui.sendTransaction(transaction);
}