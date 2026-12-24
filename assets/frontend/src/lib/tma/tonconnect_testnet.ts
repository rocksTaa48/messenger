import { TonConnectUI, CHAIN, UserRejectsError } from '@tonconnect/ui';
import { Address, beginCell, Cell, toNano } from '@ton/core';

const MANIFEST_URL = 'https://62.133.62.80.sslip.io/tonconnect-manifest.json';
const JETTON_MASTER = 'kQCyN2B6WLiUYFxL0gFGncVZr8kHkbq5iOrbUFWhjhs3Di3u';
const RECIPIENT = '0QAqZEJv_B8Uu9xWN4q_risxHDo7PsnVPBtiA0tJupJG3zVo';
const JETTON_DECIMALS = 6;
const ATTACH_TON = toNano('0.06');
const TRANSACTION_TIMEOUT = 600;

const TONAPI_BASE = 'https://testnet.tonapi.io/v2';
const TONAPI_KEY: string = import.meta.env.VITE_TONAPI_KEY ?? 'AEZNBMJTHO3KZ7QAAAANO57475MQTL2RRTBFBTK4KISX3T6VT34TUSRR7ZG2SVZFUALP2TI';
const TWA_RETURN_URL = 'https://t.me/ka_robot_bot/aichatbot';

/** Точный парс суммы без float: "12.5" -> 12_500_000n */
function parseUnits(amount: string | number): bigint {
    const s = String(amount).trim();
    if (!/^\d+(\.\d+)?$/.test(s)) throw new Error('Некорректная сумма USDT');
    const [whole, frac = ''] = s.split('.');
    if (frac.length > JETTON_DECIMALS) throw new Error(`Максимум ${JETTON_DECIMALS} знака после точки`);
    const units = BigInt(whole + frac.padEnd(JETTON_DECIMALS, '0'));
    if (units <= 0n) throw new Error('Сумма должна быть больше 0');
    return units;
}

class TonConnectTestnetService {
    private static instance: TonConnectTestnetService | null = null;
    private constructor() {}
    public static getInstance(): TonConnectTestnetService {
        this.instance ??= new TonConnectTestnetService();
        return this.instance;
    }

    private ui!: TonConnectUI;
    private initPromise: Promise<void> | null = null;
    private jettonWalletCache = new Map<string, string>();

    private initialize(): Promise<void> {
        this.initPromise ??= (async () => {
            this.ui = new TonConnectUI({ manifestUrl: MANIFEST_URL });
            this.ui.uiOptions = {
                actionsConfiguration: { twaReturnUrl: TWA_RETURN_URL },
            };
            this.ui.setConnectionNetwork(CHAIN.TESTNET); // '-3'
            await this.ui.connectionRestored;
        })();
        return this.initPromise;
    }

    private async ensureConnected(): Promise<string> {
        await this.initialize();
        if (this.ui.account) return this.ui.account.address;

        await this.ui.openModal();
        return new Promise<string>((resolve, reject) => {
            let offStatus = () => {};
            let offModal = () => {};
            const cleanup = () => { offStatus(); offModal(); };

            offStatus = this.ui.onStatusChange((wallet) => {
                if (wallet) { cleanup(); resolve(wallet.account.address); }
            });
            offModal = this.ui.onModalStateChange((state) => {
                if (state.status === 'closed' && !this.ui.connected) {
                    cleanup();
                    reject(new Error('Кошелёк не подключён'));
                }
            });
        });
    }

    private async resolveJettonWalletAddress(owner: string): Promise<string> {
        const cached = this.jettonWalletCache.get(owner);
        if (cached) return cached;

        const headers: Record<string, string> = {};
        if (TONAPI_KEY) headers.Authorization = `Bearer ${TONAPI_KEY}`;

        const res = await fetch(
            `${TONAPI_BASE}/blockchain/accounts/${JETTON_MASTER}/methods/get_wallet_address?args=${encodeURIComponent(owner)}`,
            { headers },
        );
        if (!res.ok) throw new Error(`TonAPI error: ${res.status}`);
        const data = await res.json();
        if (!data.success || data.exit_code !== 0) throw new Error('get_wallet_address не выполнен');

        let address: Address;
        if (data.decoded?.jetton_wallet_address) {
            address = Address.parse(data.decoded.jetton_wallet_address);
        } else if (data.stack?.[0]?.cell) {
            address = Cell.fromBoc(data.stack[0].cell)[0].beginParse().loadAddress();
        } else {
            throw new Error('Пустой ответ TonAPI');
        }

        const friendly = address.toString({ urlSafe: true });
        this.jettonWalletCache.set(owner, friendly);
        return friendly;
    }

    private prepareTransfer(units: bigint, orderId: string, sender: string): string {
        return beginCell()
            .storeUint(0x0f8a7ea5, 32)              // op::transfer
            .storeUint(0n, 64)                      // query_id
            .storeCoins(units)
            .storeAddress(Address.parse(RECIPIENT)) // destination
            .storeAddress(Address.parse(sender))    // response_destination: сдача юзеру
            .storeBit(0)                            // no custom_payload
            .storeCoins(1n)                         // forward: только notification
            .storeBit(1)
            .storeRef(beginCell().storeUint(0, 32).storeStringTail(orderId).endCell())
            .endCell()
            .toBoc({ idx: false })
            .toString('base64');
    }

    private async sendTransaction(jettonWallet: string, payload: string, sender: string) {
        try {
            return await this.ui.sendTransaction({
                validUntil: Math.floor(Date.now() / 1000) + TRANSACTION_TIMEOUT,
                network: CHAIN.TESTNET,
                from: sender,
                messages: [{
                    address: jettonWallet,
                    amount: ATTACH_TON.toString(),
                    payload,
                }],
            });
        } catch (e) {
            if (e instanceof UserRejectsError) throw new Error('Платёж отклонён в кошельке');
            console.error('Transaction error:', e);
            throw new Error('Ошибка при отправке транзакции');
        }
    }

    async payWithTonConnect(amountUsdt: string | number, orderId: string) {
        const units = parseUnits(amountUsdt);
        const sender = await this.ensureConnected();
        const jettonWallet = await this.resolveJettonWalletAddress(sender);
        const payload = this.prepareTransfer(units, orderId, sender);
        const result = await this.sendTransaction(jettonWallet, payload, sender);

        return {
            boc: result.boc,
            orderId,
            sender,
            jettonWallet,
            amountUnits: units.toString(),
        };
    }
}

export const tonConnectService = TonConnectTestnetService.getInstance();

export async function payWithTonConnect(amountUsdt: string | number, orderId: string) {
    return tonConnectService.payWithTonConnect(amountUsdt, orderId);
}