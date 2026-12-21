import { TonConnectUI } from '@tonconnect/ui';
import { Address, beginCell, toNano } from '@ton/core';
import { TonClient } from '@ton/ton';

const MANIFEST_URL = 'https://62.133.62.80.sslip.io/tonconnect-manifest.json';
const JETTON_MASTER = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs'; // USDT mainnet
const JETTON_DECIMALS = 6;
const RECIPIENT = 'UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx';
const NETWORK = '-239'; // mainnet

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
        tonClient = new TonClient({
            endpoint: 'https://toncenter.com/api/v2/jsonRPC',
        });
    }
    return tonClient;
}

async function ensureConnected(ui: TonConnectUI): Promise<string> {
    await ui.connectionRestored;
    if (ui.account?.address) return ui.account.address;

    ui.openModal();
    return new Promise<string>((resolve, reject) => {
        let settled = false;
        let unsub: (() => void) | null = null;

        const done = (err: Error | null, addr?: string) => {
            if (settled) return;
            settled = true;
            clearTimeout(timeout);
            clearInterval(modalCheck);
            try { unsub?.(); } catch {}
            err ? reject(err) : resolve(addr!);
        };

        const timeout = setTimeout(() => done(new Error('Таймаут подключения')), 60_000);

        const modalCheck = setInterval(() => {
            if (settled) { clearInterval(modalCheck); return; }
            // @ts-ignore
            if (ui.modal?.isOpen === false && !ui.account?.address) {
                done(new Error('Окно подключения закрыто'));
            }
        }, 500);

        unsub = ui.onStatusChange((wallet) => {
            if (wallet?.account?.address) done(null, wallet.account.address);
        });
    });
}

async function resolveJettonWalletAddress(master: string, owner: string): Promise<string> {
    const client = getClient();
    const result = await client.runMethod(
        Address.parse(master),
        'get_wallet_address',
        [{ type: 'slice', cell: beginCell().storeAddress(Address.parse(owner)).endCell() }]
    );
    const walletAddress = result.stack.readAddress();
    return walletAddress.toString({ urlSafe: true, bounceable: true });
}

export async function payWithTonConnect(amountUsdt: number, orderId: string) {
    if (!Number.isFinite(amountUsdt) || amountUsdt <= 0) {
        throw new Error('Некорректная сумма');
    }

    const ui = getUI();
    const sender = await ensureConnected(ui);

    const userJettonWallet = await resolveJettonWalletAddress(JETTON_MASTER, sender);

    // USDT: 6 decimals, не toNano
    const jettonAmount = BigInt(Math.round(amountUsdt * 10 ** JETTON_DECIMALS));

    // forward_payload: комментарий с orderId (TEP-74, Either Cell ^Cell)
    const commentCell = beginCell()
        .storeUint(0, 32)
        .storeStringTail(orderId)
        .endCell();

    // TEP-74 transfer#0f8a7ea5 body — строго по официальному примеру
    const transferBody = beginCell()
        .storeUint(0x0f8a7ea5, 32)          // transfer op
        .storeUint(0n, 64)                  // query_id
        .storeCoins(jettonAmount)           // jetton amount
        .storeAddress(Address.parse(RECIPIENT))
        .storeAddress(Address.parse(sender)) // response_destination
        .storeBit(0)                        // custom_payload: none
        .storeCoins(1n)                     // forward_gram_amount: 1 nanogram
        .storeBit(1)                        // forward_payload: as ref
        .storeRef(commentCell)
        .endCell()
        .toBoc()
        .toString('base64');

    return await ui.sendTransaction({
        validUntil: Math.floor(Date.now() / 1000) + 600,
        network: NETWORK,
        messages: [{
            address: userJettonWallet,       // jetton wallet пользователя
            amount: toNano('0.05').toString(), // GRAM на выполнение
            payload: transferBody,
        }],
    });
}