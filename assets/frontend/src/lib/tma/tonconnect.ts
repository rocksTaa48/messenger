import { TonConnectUI, isWalletInfoRemote } from '@tonconnect/ui';
import { beginCell, toNano, Address } from '@ton/core';

const MANIFEST_URL = "https://62.133.62.80.sslip.io/tonconnect-manifest.json";
const RECIPIENT_ADDR = "UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx";

// ОФИЦИАЛЬНЫЙ МАСТЕР-АДРЕС USDT В TON MAINNET.
const USDT_MASTER_ADDRESS = "EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs";

let tonConnectUI: TonConnectUI | null = null;

export function getTonConnectUI(): TonConnectUI {
    if (!tonConnectUI) {
        tonConnectUI = new TonConnectUI({
            manifestUrl: MANIFEST_URL,
            buttonRootId: 'ton-connect-button', // Не обязателен, если открываем модалку программно
        });

        // Принудительно темная/светлая тема из Telegram
        const tg = (window as any).Telegram?.WebApp;
        if (tg?.colorScheme) {
            tonConnectUI.uiOptions = {
                uiPreferences: { theme: tg.colorScheme === 'dark' ? 'DARK' : 'LIGHT' }
            };
        }
    }
    return tonConnectUI;
}

/**
 * Собирает payload для трансфера USDT (Jetton Transfer)
 * USDT имеет 6 знаков после запятой.
 */
function buildUsdtTransferPayload(amountUsdt: number, userAddress: string) {
    const amountNano = BigInt(Math.round(amountUsdt * 1_000_000)); // 6 decimals
    const recipientAddr = Address.parse(RECIPIENT_ADDR);
    const userAddr = Address.parse(userAddress);

    // 0.05 TON на газ и forward-сообщение (чтобы транзакция точно прошла и кошелек получателя уведомился)
    const forwardTonAmount = toNano('0.05');

    const body = beginCell()
        .storeUint(0xf8a7ea5, 32) // opcode jetton_transfer
        .storeUint(0, 64)         // query_id
        .storeCoins(amountNano)   // количество USDT в нано-единицах
        .storeAddress(recipientAddr) // кому отправляем
        .storeAddress(userAddr)   // куда вернуть сдачу (excess)
        .storeBit(0)              // custom_payload: null
        .storeCoins(forwardTonAmount) // forward_ton_amount
        .storeBit(0)              // forward_payload: null (можно добавить комментарий, если нужно)
        .endCell();

    return body.toBoc().toString('base64');
}

export async function payWithTonConnect(amountUsdt: number) {
    const ui = getTonConnectUI();

    // 1. Если кошелек не подключен, открываем модалку выбора
    if (!ui.connected || !ui.account) {
        await ui.openModal();
    }

    // 2. После закрытия модалки проверяем, подключился ли пользователь
    if (!ui.connected || !ui.account) {
        throw new Error('Wallet connection cancelled');
    }

    const userAddress = ui.account.address;

    // 3. Формируем транзакцию
    const payload = buildUsdtTransferPayload(amountUsdt, userAddress);

    const transaction = {
        validUntil: Math.floor(Date.now() / 1000) + 600, // 10 минут на подписание
        messages: [
            {
                address: USDT_MASTER_ADDRESS, // Отправляем запрос НА смарт-контракт USDT, а не на адрес получателя напрямую!
                amount: toNano('0.1').toString(), // 0.1 TON на газ самой транзакции джетона
                payload: payload,
            }
        ]
    };

    // 4. Отправляем на подписание в кошелек
    const result = await ui.sendTransaction(transaction);

    console.log('[tonconnect] ✅ Transaction sent:', result);
    return result;
}

export function disconnectTonConnect() {
    if (tonConnectUI) {
        tonConnectUI.disconnect();
    }
}