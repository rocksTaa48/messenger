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
    if (ui.connected && ui.account) return ui.account.address;
    await ui.openModal();
    if (ui.connected && ui.account) return ui.account.address;
    throw new Error('Connection cancelled by user');
}

// ⚠️ НОВОЕ: Получаем адрес Jetton Wallet пользователя
async function getUserJettonWalletAddress(userAddress: string): Promise<string> {
    const res = await fetch(
        `https://tonapi.io/v2/accounts/${userAddress}/jettons/${USDT_MASTER_ADDRESS}`
    );

    if (!res.ok) {
        throw new Error('Не удалось получить USDT кошелек пользователя');
    }

    const data = await res.json();
    return data.wallet_address.address;
}

export async function payWithTonConnect(amountUsdt: number, orderId: string) {
    const ui = getTonConnectUI();
    const userAddress = await ensureConnected(ui);

    // ⚠️ КРИТИЧНО: Получаем Jetton Wallet пользователя
    const userJettonWallet = await getUserJettonWalletAddress(userAddress);

    const amountNano = BigInt(Math.round(amountUsdt * 1_000_000));
    const recipientAddr = Address.parse(RECIPIENT_ADDR);
    const userAddr = Address.parse(userAddress);

    // ⚠️ ИСПРАВЛЕНО: Добавляем opcode 0 для текстового комментария
    const forwardPayload = beginCell()
        .storeUint(0, 32) // ⚠️ opcode для текстового комментария
        .storeStringTail(orderId)
        .endCell();

    const body = beginCell()
        .storeUint(0xf8a7ea5, 32) // op::jetton_transfer
        .storeUint(0, 64)         // query_id
        .storeCoins(amountNano)   // сумма USDT
        .storeAddress(recipientAddr) // кому (наш кошелек)
        .storeAddress(userAddr)   // куда вернуть excess
        .storeBit(0)              // custom_payload = null
        .storeCoins(toNano('0.05')) // forward_ton_amount
        .storeBit(1)              // forward_payload присутствует
        .storeRef(forwardPayload) // order_id с правильным префиксом
        .endCell();

    const transaction = {
        validUntil: Math.floor(Date.now() / 1000) + 300,
        messages: [{
            // ⚠️ КРИТИЧНО: Отправляем на Jetton Wallet пользователя, а не на мастер!
            address: userJettonWallet,
            amount: toNano('0.15').toString(),
            payload: body.toBoc().toString('base64'),
        }]
    };

    return await ui.sendTransaction(transaction);
}