import { TonConnectUI } from '@tonconnect/ui';
import { beginCell, toNano, Address } from '@ton/core';

const MANIFEST_URL = "https://62.133.62.80.sslip.io/tonconnect-manifest.json";
const RECIPIENT_ADDR = "UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx";
const USDT_MASTER_ADDRESS = "EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs";

const TONAPI_KEY = "AEZNBMJTHO3KZ7QAAAANO57475MQTL2RRTBFBTK4KISX3T6VT34TUSRR7ZG2SVZFUALP2TI";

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
        const unsubscribe = ui.onStatusChange((wallet) => {
            if (wallet && wallet.account) {
                unsubscribe();
                unsubscribeModal();
                resolve(wallet.account.address);
            }
        });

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
    const userAddr = Address.parse(userAddress).toString({ urlSafe: true });
    const masterAddr = Address.parse(USDT_MASTER_ADDRESS).toString({ urlSafe: true });

    const url = `https://tonapi.io/v2/accounts/${userAddr}/jettons/${masterAddr}`;

    const response = await fetch(url, {
        headers: {
            'Authorization': `Bearer ${TONAPI_KEY}`,
            'Accept': 'application/json'
        }
    });

    if (!response.ok) {
        const errorText = await response.text();
        console.error('TonAPI Error:', response.status, errorText);

        if (response.status === 404) {
            throw new Error('USDT-кошелек не найден. Убедитесь, что на балансе есть USDT.');
        }
        throw new Error(`Ошибка TonAPI: ${response.status}`);
    }

    const data = await response.json();

    if (!data.wallet_address?.address) {
        throw new Error('Адрес USDT-кошелька не найден в ответе API.');
    }

    return Address.parse(data.wallet_address.address).toString({ bounceable: true });
}

export async function payWithTonConnect(amountUsdt: number, orderId: string) {
    if (!Number.isFinite(amountUsdt) || amountUsdt <= 0) {
        throw new Error('Некорректная сумма платежа');
    }

    const ui = getTonConnectUI();
    const userAddress = await ensureConnected(ui);

    // Получаем персональный Jetton Wallet пользователя
    const userJettonWallet = await getUserJettonWalletAddress(userAddress);

    const amountNano = BigInt(Math.round(amountUsdt * 1_000_000));
    const recipientAddr = Address.parse(RECIPIENT_ADDR);
    const userAddr = Address.parse(userAddress);

    // Комментарий с orderId
    const forwardPayload = beginCell()
        .storeUint(0, 32)
        .storeStringTail(orderId)
        .endCell();

    // Тело сообщения TEP-74 jetton_transfer
    const body = beginCell()
        .storeUint(0xf8a7ea5, 32)       // op::jetton_transfer
        .storeUint(0, 64)               // query_id
        .storeCoins(amountNano)         // сумма USDT
        .storeAddress(recipientAddr)    // кому (ваш кошелек)
        .storeAddress(userAddr)         // куда вернуть остаток газа
        .storeBit(0)                    // custom_payload = null
        .storeCoins(toNano('0.01'))     // forward_ton_amount
        .storeBit(1)                    // forward_payload в ref-ячейке
        .storeRef(forwardPayload)
        .endCell();

    // Отправляем транзакцию на кошелек юзера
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