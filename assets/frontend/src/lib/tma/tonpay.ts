import { TonConnectUI } from '@tonconnect/ui';
import { Address, beginCell, toNano } from '@ton/core';
import { TonClient } from '@ton/ton';

const MANIFEST_URL = 'https://62.133.62.80.sslip.io/tonconnect-manifest.json';
const RECIPIENT_ADDR = 'UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx';

// USDT jetton master в mainnet TON
const USDT_MASTER = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
const USDT_DECIMALS = 6;
// Столько TON прикладывается к сообщению на газ + forward. Излишек вернётся.
const GAS_TON = '0.05';

let tonConnectUI: TonConnectUI | null = null;
let tonClient: TonClient | null = null;

function getUI(): TonConnectUI {
    if (!tonConnectUI) {
        tonConnectUI = new TonConnectUI({ manifestUrl: MANIFEST_URL });
    }
    return tonConnectUI;
}

function getClient(): TonClient {
    if (!tonClient) {
        tonClient = new TonClient({ endpoint: 'https://toncenter.com/api/v2/jsonRPC' });
    }
    return tonClient;
}

// Экспорт сохранён — вызывается из App.svelte
export function preloadTonPay() {
    setTimeout(() => {
        try {
            getUI();
            getClient();
        } catch (e) {
            console.warn('[tonconnect] preload failed:', e);
        }
    }, 5000);
}

async function resolveJettonWallet(ownerAddr: string): Promise<string> {
    const client = getClient();
    const res = await client.runMethod(
        Address.parse(USDT_MASTER),
        'get_wallet_address',
        [{ type: 'slice', cell: beginCell().storeAddress(Address.parse(ownerAddr)).endCell() }]
    );
    return res.stack.readAddress().toString();
}

async function ensureConnected(ui: TonConnectUI): Promise<string> {
    // connectionRestored резолвится в true/false после чтения localStorage
    await ui.connectionRestored;

    if (ui.account?.address) {
        return ui.account.address;
    }

    // открываем модалку и ждём подключения
    ui.openModal();

    return new Promise<string>((resolve, reject) => {
        const timeout = setTimeout(() => {
            unsub();
            reject(new Error('Wallet connection timeout'));
        }, 120_000);

        const unsub = ui.onStatusChange((wallet) => {
            if (wallet?.account?.address) {
                clearTimeout(timeout);
                unsub();
                resolve(wallet.account.address);
            }
        });
    });
}

// Экспорт сохранён — вызывается из SettingsWindow.svelte
export async function initiateTonPay(amount: number, _asset: string = 'USDT') {
    console.log('[tonconnect] initiateTonPay:', { amount, _asset });

    const ui = getUI();
    const accountAddr = await ensureConnected(ui);

    const jettonWalletAddr = await resolveJettonWallet(accountAddr);

    // USDT: 6 decimals, не toNano!
    const amountAtomic = BigInt(Math.round(amount * 10 ** USDT_DECIMALS));

    // forward_payload пустой. Если позже захочешь матчить по order_id —
    // замени на beginCell().storeUint(0, 32).storeStringTail(orderId).endCell()
    const forwardPayload = beginCell().endCell();

    const body = beginCell()
        .storeUint(0xf8a7ea5, 32)          // TEP-74 transfer opcode
        .storeUint(0, 64)                  // query_id
        .storeCoins(amountAtomic)          // количество USDT
        .storeAddress(Address.parse(RECIPIENT_ADDR))
        .storeAddress(Address.parse(accountAddr))
        .storeBit(0)                       // custom_payload = null
        .storeCoins(toNano(GAS_TON))       // forward_ton_amount (газ)
        .storeBit(1)                       // forward_payload как ref
        .storeRef(forwardPayload)
        .endCell();

    const result = await ui.sendTransaction({
        validUntil: Math.floor(Date.now() / 1000) + 600,
        network: '-239', // mainnet
        messages: [{
            address: jettonWalletAddr,
            amount: toNano(GAS_TON).toString(),
            payload: body.toBoc().toString('base64'),
        }],
    });

    console.log('[tonconnect] sendTransaction result:', result);
    return result;
}