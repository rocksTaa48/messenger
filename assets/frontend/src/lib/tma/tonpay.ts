const MANIFEST_URL = "https://62.133.62.80.sslip.io/tonconnect-manifest.json";
const RECIPIENT_ADDR = "UQAs4p2whFgciRV2X_Lqwt8omTDYRyvTYQVOjiok6Kv_udSx";

let sdkPromise: Promise<{
    tonPayUI: any;
    createTonPayTransfer: typeof import("@ton-pay/api").createTonPayTransfer;
}> | null = null;

function loadSDK() {
    if (!sdkPromise) {
        sdkPromise = (async () => {
            console.log('[tonpay] background loading started...');
            const [{ createTonPay }, { createTonPayTransfer }] = await Promise.all([
                import("@ton-pay/ui/vanilla"),
                import("@ton-pay/api"),
            ]);

            const tonPayUI = createTonPay({
                manifestUrl: MANIFEST_URL,
            });

            console.log('[tonpay] SDK ready in background');
            return { tonPayUI, createTonPayTransfer };
        })().catch((err) => {
            // Сбрасываем кэш если не удалось скачать или инициализировать сам SDK
            sdkPromise = null;
            console.error('[tonpay] SDK init failed:', err);
            throw err;
        });
    }
    return sdkPromise;
}

// Вызываем функцию один раз после старта приложения
export function preloadTonPay() {
    // Даем основному UI отрендериться 5 сек
    setTimeout(() => {
        loadSDK().catch(() => {}); // глушим unhandled rejection в фоне, ошибка обработается при клике
    }, 5000);
}

export async function initiateTonPay(amount: number, asset: string = "TON") {
    console.log('[tonpay] initiateTonPay called:', { amount, asset });

    try {
        // Если фон уже всё скачал то все отрендерится мгновенно
        // Если юзер нажал кнопку в первую же секунду после входа, то просто подождет окончания загрузки.
        const { tonPayUI, createTonPayTransfer } = await loadSDK();

        const result = await tonPayUI.pay(async (senderAddr: string) => {
            const transfer = await createTonPayTransfer(
                {
                    amount,
                    asset,
                    recipientAddr: RECIPIENT_ADDR,
                    senderAddr,
                },
                {
                    chain: "mainnet",
                    apiKey: "AEZNBMJTHO3KZ7QAAAANO57475MQTL2RRTBFBTK4KISX3T6VT34TUSRR7ZG2SVZFUALP2TI"
                }
            );
            return transfer;
        });

        console.log('[tonpay] ✅ result:', result);
        return result;
    } catch (error) {
        console.error('[tonpay] ❌ payment error:', error);
        throw error;
    }
}
