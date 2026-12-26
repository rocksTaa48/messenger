import type { Channel } from 'phoenix';
import { getState, send, update } from './core';

export function registerPaymentListeners(channel: Channel) {
    channel.on('payment:invoice_created', (payload) => {
        console.log('🎯 payment:invoice_created получен:', payload);
        update(state => ({
            ...state,
            payment: { ...state.payment, status: 'waiting', data: payload, error: null },
        }));
    });

    // 2. Оплата прошла
    channel.on('payment:completed', (payload: { payment_id: number; user_id: number; tx_hash: string }) => {
        const currentState = getState();
        if (currentState.user?.id !== payload.user_id) return;

        update(state => ({
            ...state,
            payment: {
                ...state.payment,
                status: 'completed',
                data: state.payment.data ? { ...state.payment.data, tx_hash: payload.tx_hash } : null,
            },
        }));
    });

    // 3. Ошибка создания / обработки
    channel.on('payment:error', (payload: { message: string }) => {
        update(state => ({
            ...state,
            payment: { ...state.payment, status: 'failed', error: payload.message },
        }));
    });
}

// ============================================================================
// ДЕЙСТВИЯ ПЛАТЕЖЕЙ
// ============================================================================
// ============================================================================
// --------------------- Прием платежа через Telegram Stars -------------------
// ============================================================================

export function createStarsInvoice(stars: number) {
    update(state => ({
        ...state,
        payment: { ...state.payment, status: 'creating', error: null, data: null },
    }));

    const pushRequest = send('user:click_create_stars_invoice', { stars });

    if (!pushRequest) {
        update(state => ({
            ...state,
            payment: { ...state.payment, status: 'failed', error: 'Соединение с сервером потеряно' },
        }));
        return;
    }

    pushRequest.receive('ok', (resp: any) => {
        update(state => ({
            ...state,
            payment: {
                ...state.payment,
                status: 'waiting',
                data: {
                    order_id: resp.order_id,
                    invoice_link: resp.invoice_link,
                    stars: stars,
                },
                error: null,
            },
        }));
    });

    pushRequest.receive('error', (resp: any) => {
        update(state => ({
            ...state,
            payment: { ...state.payment, status: 'failed', error: resp.message || 'Ошибка' },
        }));
    });
}
// ============================================================================
// ----------------------- Прием платежа через ClusterPay ---------------------
// ============================================================================
export function createPaymentInvoice(amount: number, network: string) {
    update(state => ({
        ...state,
        payment: { ...state.payment, status: 'creating', error: null, data: null },
    }));

    const pushRequest = send('user:click_create_invoice', { amount, network });

    if (!pushRequest) {
        update(state => ({
            ...state,
            payment: { ...state.payment, status: 'failed', error: 'Соединение с сервером потеряно' },
        }));
        return;
    }

    pushRequest.receive('error', (resp: any) => {
        update(state => ({
            ...state,
            payment: {
                ...state.payment,
                status: 'failed',
                error: resp.message || 'Не удалось создать инвойс',
            },
        }));
    });
}

// ============================================================================
// ----------------------- Прием платежа через Ton Connect --------------------
// ============================================================================
export function createTonInvoice(amount: number) {
    update(state => ({
        ...state,
        payment: { ...state.payment, status: 'creating', error: null, data: null },
    }));

    const pushRequest = send('user:click_create_ton_invoice', { amount });

    if (!pushRequest) {
        update(state => ({
            ...state,
            payment: { ...state.payment, status: 'failed', error: 'Соединение с сервером потеряно' },
        }));
        return;
    }

    pushRequest.receive('ok', (resp: any) => {
        update(state => ({
            ...state,
            payment: {
                ...state.payment,
                status: 'waiting',
                data: {
                    order_id: resp.order_id,
                    amount: amount,
                    asset: 'USDT'
                },
                error: null
            },
        }));
    });

    pushRequest.receive('error', (resp: any) => {
        update(state => ({
            ...state,
            payment: {
                ...state.payment,
                status: 'failed',
                error: resp.message || 'Не удалось создать инвойс',
            },
        }));
    });
}

export function resetPaymentState() {
    update(state => ({
        ...state,
        payment: { status: 'idle', data: null, error: null },
    }));
}

export function refreshUserBalance() {
    const push = send('user:show_user_balance', {});

    if (!push) {
        console.warn("Socket не подключен, невозможно обновить баланс");
        return;
    }

    push
        .receive('ok', (response: any) => {
            const newCredits = response.user.credits;

            update(state => {
                const currentUser = state.user || {};
                return {
                    ...state,
                    user: {
                        ...currentUser,
                        credits: newCredits
                    }
                };
            });
        })
        .receive('error', (err: any) => {
            console.error("Ошибка при получении баланса:", err);
        });
}