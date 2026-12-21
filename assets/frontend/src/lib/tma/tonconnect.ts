import { TonConnectUI } from '@tonconnect/ui';
import { Address, beginCell, toNano } from '@ton/core';

const MANIFEST_URL = 'https://62.133.62.80.sslip.io/tonconnect-manifest.json';
const JETTON_MASTER = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs'; // USDT mainnet
const JETTON_DECIMALS = 6;
const RECIPIENT = 'UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx';
const NETWORK = '-239'; // mainnet

let tonConnectUI: TonConnectUI | null = null;

function getUI(): TonConnectUI {
    if (!tonConnectUI) {
        tonConnectUI = new TonConnectUI({ manifestUrl: MANIFEST_URL });
    }
    return tonConnectUI;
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

// Официальный формат TonCenter v2: ['tvm.Slice', base64BoC]
async function resolveJettonWalletAddress(master: string, owner: string): Promise<string> {
    const ownerSlice = beginCell()
        .storeAddress(Address.parse(owner))
        .endCell()
        .toBoc()
        .toString('base64');

    const res = await fetch('https://toncenter.com/api/v2/runGetMethod', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
            address: master,
            method: 'get_wallet_address',
            stack: [['tvm.Slice', ownerSlice]],
        }),
    });

    if (!res.ok) {
        throw new Error(`TonCenter HTTP ${res.status}: ${await res.text()}`);
    }

    const data = await res.json();
    if (!data.ok) {
        throw new Error(`TonCenter error: ${JSON.stringify(data)}`);
    }

    const first = data.result?.stack?.[0];
    if (!first || first[0] !== 'slice') {
        throw new Error('Не удалось прочитать адрес jetton-кошелька из ответа');
    }

    // В ответе first[1].bytes — base64 BoC
    const addr = Address.parse(first[1].bytes);
    return addr.toString({ urlSafe: true, bounceable: true });
}

export async function payWithTonConnect(amountUsdt: number, orderId: string) {
    if (!Number.isFinite(amountUsdt) || amountUsdt <= 0) {
        throw new Error('Некорректная сумма');
    }

    const ui = getUI();
    const sender = await ensureConnected(ui);
    const userJettonWallet = await resolveJettonWalletAddress(JETTON_MASTER, sender);

    const jettonAmount = BigInt(Math.round(amountUsdt * 10 ** JETTON_DECIMALS));

    const commentCell = beginCell()
        .storeUint(0, 32)
        .storeStringTail(orderId)
        .endCell();

    const transferBody = beginCell()
        .storeUint(0x0f8a7ea5, 32)
        .storeUint(0n, 64)
        .storeCoins(jettonAmount)
        .storeAddress(Address.parse(RECIPIENT))
        .storeAddress(Address.parse(sender))
        .storeBit(0)
        .storeCoins(1n)
        .storeBit(1)
        .storeRef(commentCell)
        .endCell()
        .toBoc()
        .toString('base64');

    return await ui.sendTransaction({
        validUntil: Math.floor(Date.now() / 1000) + 600,
        network: NETWORK,
        messages: [{
            address: userJettonWallet,
            amount: toNano('0.05').toString(),
            payload: transferBody,
        }],
    });
}