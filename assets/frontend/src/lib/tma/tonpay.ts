import { Address, beginCell, toNano } from '@ton/core';
import { TonClient } from '@ton/ton';
import { TonConnectUI } from '@tonconnect/ui';

const JETTON_MASTER = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
const JETTON_DECIMALS = 6;
const RECIPIENT = 'UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx';

const tonConnectUI = new TonConnectUI({ manifestUrl: 'https://62.133.62.80.sslip.io/tonconnect-manifest.json' });

async function sendUsdt(amountUsdt: number, comment?: string) {
    await tonConnectUI.connectionRestored;
    const account = tonConnectUI.account;
    if (!account?.address) throw new Error('Wallet not connected');

    const client = new TonClient({ endpoint: 'https://toncenter.com/api/v2/jsonRPC' });
    const jettonWallet = await resolveJettonWallet(JETTON_MASTER, account.address, client);

    const amountAtomic = BigInt(Math.round(amountUsdt * 10 ** JETTON_DECIMALS));
    const forwardPayload = comment
        ? beginCell().storeUint(0, 32).storeStringTail(comment).endCell()
        : beginCell().endCell();

    const body = beginCell()
        .storeUint(0xf8a7ea5, 32)          // TEP-74 transfer opcode
        .storeUint(0, 64)                  // query_id
        .storeCoins(amountAtomic)          // jetton amount
        .storeAddress(Address.parse(RECIPIENT))
        .storeAddress(Address.parse(account.address))
        .storeBit(0)                       // no custom payload
        .storeCoins(toNano('0.05'))        // forward_ton_amount (газ)
        .storeBit(1)                       // forward_payload as ref
        .storeRef(forwardPayload)
        .endCell();

    return tonConnectUI.sendTransaction({
        validUntil: Math.floor(Date.now() / 1000) + 600,
        network: '-239',                   // mainnet
        messages: [{
            address: jettonWallet,
            amount: toNano('0.05').toString(),
            payload: body.toBoc().toString('base64'),
        }],
    });
}