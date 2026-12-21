import { TonConnectUI } from '@tonconnect/ui';
import { beginCell, toNano, Address, Cell } from '@ton/core';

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

    // Вызываем get_wallet_address на контракте USDT-мастера
    const response = await fetch('https://toncenter.com/api/v2/runGetMethod', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
            address: masterAddr,
            method: 'get_wallet_address',
            stack: [
                ['slice', beginCell().storeAddress(Address.parse(userAddr)).endCell().toBoc().toString('base64')]
            ]
        })
    });

    if (!response.ok) {
        throw new Error(`TonCenter HTTP ${response.status}`);
    }

    const data = await response.json();
    if (!data.ok) {
        throw new Error(`TonCenter error: ${JSON.stringify(data)}`);
    }

    // В ответе stack[0] — это адрес jetton-кошелька в формате slice
    const first = data.result?.stack?.[0];
    if (!first || first[0] !== 'slice') {
        throw new Error('Не удалось получить адрес jetton-кошелька');
    }

    const cell = Cell.fromBase64(first[1].bytes);
    const addr = cell.beginParse().loadAddress();
    if (!addr) throw new Error('Пустой адрес в ответе');

    return addr.toString({ bounceable: true, urlSafe: true });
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