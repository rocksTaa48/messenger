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

    return new Promise((resolve, reject) => {
        // Подписываемся на изменение статуса подключения
        const unsubscribe = ui.onStatusChange((wallet) => {
            if (wallet && wallet.account) {
                unsubscribe();
                unsubscribeModal();
                resolve(wallet.account.address);
            }
        });

        // Подписываемся на закрытие модального окна без подключения
        const unsubscribeModal = ui.onModalStateChange((state) => {
            if (state.status === 'closed' && !ui.connected) {
                unsubscribe();
                unsubscribeModal();
                reject(new Error('Подключение кошелька отменено пользователем'));
            }
        });

        ui.openModal().catch((err) => {
            unsubscribe();
            unsubscribeModal();
            reject(err);
        });
    });
}

async function getUserJettonWalletAddress(userAddress: string): Promise<string> {
    // Приводим raw-адрес (0:...) от TonConnect к стандартному виду
    const formattedUserAddr = Address.parse(userAddress).toString();
    const url = `https://tonapi.io{encodeURIComponent(formattedUserAddr)}/jettons/${encodeURIComponent(USDT_MASTER_ADDRESS)}`;

    const response = await fetch(url);

    if (response.status === 404) {
        throw new Error('На вашем кошельке не найден баланс USDT');
    }
    if (!response.ok) {
        throw new Error(`Ошибка сети TON при получении адреса кошелька (${response.status})`);
    }

    const data = await response.json();
    const walletAddr = data?.wallet_address?.address;

    if (!walletAddr) {
        throw new Error('Не удалось определить адрес USDT-кошелька отправителя');
    }

    // Возвращаем адрес в bounceable-формате для отправки транзакции
    return Address.parse(walletAddr).toString({ bounceable: true });
}

export async function payWithTonConnect(amountUsdt: number, orderId: string) {
    if (!Number.isFinite(amountUsdt) || amountUsdt <= 0) {
        throw new Error('Некорректная сумма платежа');
    }

    const ui = getTonConnectUI();
    const userAddress = await ensureConnected(ui);

    // Узнаем персональный Jetton Wallet (USDT) отправителя
    const userJettonWallet = await getUserJettonWalletAddress(userAddress);

    // Переводим USDT в минимальные единицы (6 знаков после запятой)
    const amountNano = BigInt(Math.round(amountUsdt * 1_000_000));
    const recipientAddr = Address.parse(RECIPIENT_ADDR);
    const userAddr = Address.parse(userAddress);

    // Формируем комментарий (32 нулевых бита + текст orderId)
    const forwardPayload = beginCell()
        .storeUint(0, 32)
        .storeStringTail(orderId)
        .endCell();

    // Стандартное тело сообщения TEP-74 jetton_transfer
    const body = beginCell()
        .storeUint(0xf8a7ea5, 32)       // op::jetton_transfer
        .storeUint(0, 64)               // query_id
        .storeCoins(amountNano)         // сумма USDT
        .storeAddress(recipientAddr)    // кому (ваш кошелек)
        .storeAddress(userAddr)         // куда вернуть остаток газа (excess)
        .storeBit(0)                    // custom_payload = null
        .storeCoins(toNano('0.01'))     // forward_ton_amount для уведомления о комментарии
        .storeBit(1)                    // forward_payload передается в ref-ячейке
        .storeRef(forwardPayload)
        .endCell();

    const transaction = {
        validUntil: Math.floor(Date.now() / 1000) + 300,
        messages: [
            {
                address: userJettonWallet,
                amount: toNano('0.06').toString(),
                payload: body.toBoc().toString('base64'),
            },
        ],
    };

    return await ui.sendTransaction(transaction);
}
