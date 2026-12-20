import { TonConnectUI } from '@tonconnect/ui';
import { Address, beginCell, Cell, toNano } from '@ton/core';

const MANIFEST_URL = 'https://62.133.62.80.sslip.io/tonconnect-manifest.json';
const RECIPIENT_ADDR = 'UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx';

const USDT_MASTER = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
const USDT_DECIMALS = 6;
const GAS_TON = '0.05';

let tonConnectUI: TonConnectUI | null = null;

function getUI(): TonConnectUI {
    if (!tonConnectUI) {
        console.log('[tc] creating TonConnectUI...');
        tonConnectUI = new TonConnectUI({ manifestUrl: MANIFEST_URL });
        console.log('[tc] TonConnectUI created');
    }
    return tonConnectUI;
}

export function preloadTonPay() {
    setTimeout(() => {
        try {
            getUI();
        } catch (e) {
            console.warn('[tc] preload failed:', e);
        }
    }, 5000);
}

async function resolveJettonWallet(ownerAddr: string): Promise<string> {
    console.log('[tc] resolving jetton wallet for', ownerAddr);
    const ownerCell = beginCell().storeAddress(Address.parse(ownerAddr)).endCell();
    const body = {
        address: USDT_MASTER,
        method: 'get_wallet_address',
        stack: [['slice', ownerCell.toBoc().toString('base64')]],
    };
    const res = await fetch('https://toncenter.com/api/v2/runGetMethod', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
    });
    if (!res.ok) throw new Error(`toncenter HTTP ${res.status}`);
    const data = await res.json();
    console.log('[tc] runGetMethod response:', data);
    if (!data.ok) throw new Error(`toncenter error: ${JSON.stringify(data)}`);
    const first = data.result?.stack?.[0];
    if (!first || first[0] !== 'slice') throw new Error('bad stack response');
    const cell = Cell.fromBase64(first[1].bytes);
    const addr = cell.beginParse().loadAddress();
    return addr!.toString();
}

async function ensureConnected(ui: TonConnectUI): Promise<string> {
    console.log('[tc] ensureConnected start');
    await ui.connectionRestored;
    console.log('[tc] connectionRestored, account:', ui.account?.address ?? null);

    if (ui.account?.address) return ui.account.address;

    console.log('[tc] opening modal');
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
            console.log('[tc] done:', err ? `ERR ${err.message}` : `OK ${addr}`);
            err ? reject(err) : resolve(addr!);
        };

        const timeout = setTimeout(() => {
            done(new Error('Таймаут подключения кошелька (60с)'));
        }, 60_000);

        // Отслеживаем закрытие модалки без подключения
        const modalCheck = setInterval(() => {
            if (settled) { clearInterval(modalCheck); return; }
            // @ts-ignore — поле есть в runtime
            const modalOpen = (ui as any).modal?.isOpen;
            if (modalOpen === false && !ui.account?.address) {
                done(new Error('Вы закрыли окно подключения без выбора кошелька'));
            }
        }, 500);

        unsub = ui.onStatusChange((wallet) => {
            console.log('[tc] status change:', wallet);
            if (wallet?.account?.address) {
                done(null, wallet.account.address);
            }
        });
    });
}

export async function initiateTonPay(amount: number, _asset: string = 'USDT') {
    console.log('[tc] initiateTonPay:', amount, _asset);
    const ui = getUI();
    const accountAddr = await ensureConnected(ui);

    const jettonWalletAddr = await resolveJettonWallet(accountAddr);

    const amountAtomic = BigInt(Math.round(amount * 10 ** USDT_DECIMALS));
    const forwardPayload = beginCell().endCell();

    const body = beginCell()
        .storeUint(0xf8a7ea5, 32)
        .storeUint(0, 64)
        .storeCoins(amountAtomic)
        .storeAddress(Address.parse(RECIPIENT_ADDR))
        .storeAddress(Address.parse(accountAddr))
        .storeBit(0)
        .storeCoins(toNano(GAS_TON))
        .storeBit(1)
        .storeRef(forwardPayload)
        .endCell();

    console.log('[tc] sending tx...');
    const result = await ui.sendTransaction({
        validUntil: Math.floor(Date.now() / 1000) + 600,
        network: '-239',
        messages: [{
            address: jettonWalletAddr,
            amount: toNano(GAS_TON).toString(),
            payload: body.toBoc().toString('base64'),
        }],
    });

    console.log('[tc] sendTransaction result:', result);
    return result;
}