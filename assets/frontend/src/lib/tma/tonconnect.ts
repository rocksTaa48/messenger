import { TonConnectUI } from '@tonconnect/ui';
import { beginCell, toNano, Address } from '@ton/core';

// ⚠️ ИСПРАВЛЕНО: Должен быть полный путь к JSON файлу, а не просто домен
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
    const formattedUserAddr = Address.parse(userAddress).toString({ bounceable: true });

    // Запрос через TonAPI
    try {
        const tonApiUrl = `https://tonapi.io/v2/accounts/${encodeURIComponent(formattedUserAddr)}/jettons/${encodeURIComponent(USDT_MASTER_ADDRESS)}`;
        const response = await fetch(tonApiUrl);

        if (response.status === 404) {
            throw new Error('NO_USDT_WALLET');
        }
        if (response.ok) {
            const data = await response.json();
            const walletAddr = data?.wallet_address?.address;
            if (walletAddr) {
                return Address.parse(walletAddr).toString({ bounceable: true });
            }
        }
    } catch (err: any) {
        if (err?.message === 'NO_USDT_WALLET' || err?.message?.includes('fetch')) {
            throw new Error('На вашем кошельке отсутствует USDT или нет подключения к сети');
        }
    }

    // Резервный запрос через Toncenter API v3
    try {
        const toncenterUrl = `https://toncenter.com/api/v3/account_jettons?address=${encodeURIComponent(formattedUserAddr)}`;
        const fallbackRes = await fetch(toncenterUrl);

        if (!fallbackRes.ok) {
            throw new Error(`Ошибка сети TON (${fallbackRes.status})`);
        }

        const fallbackData = await fallbackRes.json();
        // Ищем именно USDT среди всех жетонов пользователя
        const usdtWallet = fallbackData?.jetton_wallets?.find(
            (w: any) => w.jetton.master_address === USDT_MASTER_ADDRESS
        );

        if (!usdtWallet) {
            throw new Error('На вашем кошельке отсутствует USDT');
        }

        return Address.parse(usdtWallet.address).toString({ bounceable: true });
    } catch (err) {
        throw new Error('Не удалось получить адрес USDT-кошелька. Проверьте подключение к интернету.');
    }
}

export async function payWithTonConnect(amountUsdt: number, orderId: string) {
    if (!Number.isFinite(amountUsdt) || amountUsdt <= 0) {
        throw new Error('Некорректная сумма платежа');
    }

    const ui = getTonConnectUI();
    const userAddress = await ensureConnected(ui);

    // Узнаем персональный Jetton Wallet (USDT) отправителя
    const userJettonWallet = await getUserJettonWalletAddress(userAddress);

    // Переводим USDT в минимальные единицы (6 знаков)
    const amountNano = BigInt(Math.round(amountUsdt * 1_000_000));
    const recipientAddr = Address.parse(RECIPIENT_ADDR);
    const userAddr = Address.parse(userAddress);

    // Комментарий с orderId (opcode 0 для текста)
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
        .storeCoins(toNano('0.01'))     // forward_ton_amount (достаточно для активации/коммента)
        .storeBit(1)                    // forward_payload в ref-ячейке
        .storeRef(forwardPayload)
        .endCell();

    const transaction = {
        validUntil: Math.floor(Date.now() / 1000) + 300,
        messages: [
            {
                address: userJettonWallet, // Отправляем на личный кошелек пользователя
                amount: toNano('0.06').toString(), // ~0.06 TON на газ (стандарт для jetton transfer)
                payload: body.toBoc().toString('base64'),
            },
        ],
    };

    return await ui.sendTransaction(transaction);
}