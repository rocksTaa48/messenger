import type { TonConnectUI } from '@tonconnect/ui';

const MANIFEST_URL = "https://62.133.62.80.sslip.io/tonconnect-manifest.json";
const RECIPIENT_ADDR = "UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx";
// Официальный Master Contract USDT в TON Mainnet
const USDT_MASTER_ADDRESS = "EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs";

let tonConnectUI: TonConnectUI | null = null;

export async function getTonConnectUI(): Promise<TonConnectUI> {
    if (!tonConnectUI) {
        const { TonConnectUI } = await import('@tonconnect/ui');

        tonConnectUI = new TonConnectUI({
            manifestUrl: MANIFEST_URL,
        });

        // Авто-тема из Telegram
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
    // Если уже подключен — возвращаем адрес сразу
    if (ui.connected && ui.account) {
        return ui.account.address;
    }

    // Открываем модалку
    await ui.openModal();

    // Ждем события изменения статуса
    return new Promise((resolve, reject) => {
        // Таймаут на случай, если юзер просто закрыл окно
        const timeout = setTimeout(() => {
            unsubscribe();
            reject(new Error('Connection timeout'));
        }, 60000); // 1 минута

        const unsubscribe = ui.onStatusChange((wallet) => {
            clearTimeout(timeout);
            if (wallet) {
                unsubscribe();
                resolve(wallet.account.address);
            } else {
                // Если wallet === null, значит пользователь отменил подключение
                unsubscribe();
                reject(new Error('Connection cancelled by user'));
            }
        });
    });
}

export async function payWithTonConnect(amountUsdt: number) {
    const ui = await getTonConnectUI();

    // 1. Гарантируем подключение кошелька
    const userAddress = await ensureConnected(ui);

    // 2. Динамически импортируем @ton/core только здесь
    const { beginCell, toNano, Address } = await import('@ton/core');

    const amountNano = BigInt(Math.round(amountUsdt * 1_000_000)); // USDT has 6 decimals
    const recipientAddr = Address.parse(RECIPIENT_ADDR);
    const userAddr = Address.parse(userAddress);

    // 3. Собираем Payload для Jetton Transfer
    // Важно: мы шлем транзакцию НА МАСТЕР-КОНТРАКТ USDT, а не на джетон-кошелек юзера.
    // Кошелек сам поймет, что это трансфер его USDT.
    const body = beginCell()
        .storeUint(0xf8a7ea5, 32) // op::jetton_transfer
        .storeUint(0, 64)         // query_id
        .storeCoins(amountNano)   // количество токенов
        .storeAddress(recipientAddr) // кому (наш кошелек)
        .storeAddress(userAddr)   // куда вернуть excess (сдачу газа)
        .storeBit(0)              // custom_payload null
        .storeCoins(toNano('0.05')) // forward_ton_amount (чтобы наш кошелек увидел перевод)
        .storeBit(0)              // forward_payload null
        .endCell();

    const transaction = {
        validUntil: Math.floor(Date.now() / 1000) + 300, // 5 минут
        messages: [
            {
                address: USDT_MASTER_ADDRESS, // ⚠️ Шлем именно сюда!
                amount: toNano('0.15').toString(), // 0.15 TON на газ (достаточно для USDT transfer)
                payload: body.toBoc().toString('base64'),
            }
        ]
    };

    try {
        const result = await ui.sendTransaction(transaction);
        console.log('[TON] Transaction sent:', result);
        return result;
    } catch (e) {
        console.error('[TON] Transaction failed:', e);
        throw e;
    }
}