<script lang="ts">
    import { createEventDispatcher } from 'svelte';
    import { X, Wallet, Star, Loader2, CheckCircle, AlertTriangle, ArrowLeft } from 'lucide-svelte';
    import { fade, slide } from 'svelte/transition';
    import { appState } from '../../../stores/socketStore';
    import { payWithTonConnect } from '../../tma/tonconnect_testnet';
    import StarsAmountModal from './StarsAmountModal.svelte';

    export let isOpen = false;
    const dispatch = createEventDispatcher();

    type Step = 'methods' | 'amount' | 'processing_ton' | 'success' | 'error';
    let step: Step = 'methods';
    let currentMethod: 'stars' | 'tonconnect' = 'stars';

    let amount: number = 10;
    let amountInput: string = '10';
    let errorMessage: string = '';

    let showStarsModal = false;


    $: paymentStatus = $appState.payment.status;

    // Реактивный переход в success
    $: if (paymentStatus === 'completed' && step !== 'success') {
        step = 'success';
    }

    function close() {
        isOpen = false;
        appState.resetPaymentState();
        resetLocalState();
    }

    function resetLocalState() {
        step = 'methods';
        currentMethod = 'stars';
        amount = 10;
        amountInput = '10';
        errorMessage = '';
    }

    function goBack() {
        if (step === 'amount') step = 'methods';
        else if (step === 'processing_ton' || step === 'error') step = 'amount';
    }

    function selectMethod(method: 'stars' | 'tonconnect') {
        triggerHaptic();
        if (method === 'stars') {
            close();
            showStarsModal = true;
            return;
        }
        currentMethod = method;
        step = 'amount';
    }

    function handleAmountInput(e: Event) {
        const target = e.target as HTMLInputElement;
        const value = target.value.replace(/[^0-9]/g, '');
        amountInput = value;
        amount = value === '' ? 0 : Math.min(Math.max(parseInt(value), 5), 1000);
    }

    function setQuickAmount(value: number) {
        amount = value;
        amountInput = value.toString();
    }

    async function proceedFromAmount() {
        if (amount < 5 || amount > 1000) return;
        triggerHaptic();

        step = 'processing_ton';
        try {
            appState.createTonInvoice(amount);

            await new Promise<void>((resolve, reject) => {
                const unsubscribe = appState.subscribe((state) => {
                    if (state.payment.status === 'waiting' && state.payment.data?.order_id) {
                        unsubscribe();
                        resolve();
                    } else if (state.payment.status === 'failed') {
                        unsubscribe();
                        reject(new Error(state.payment.error || 'Ошибка создания инвойса'));
                    }
                });
            });

            const orderId = $appState.payment.data.order_id;
            await payWithTonConnect(amount, orderId);

            step = 'success';
        } catch (error: any) {
            errorMessage = error.message || 'Ошибка при оплате';
            step = 'error';
        }
    }

    function triggerHaptic() {
        const tg = (window as any).Telegram?.WebApp;
        if (tg?.HapticFeedback) tg.HapticFeedback.impactOccurred('medium');
    }

    function handleStarsClosed() {
        showStarsModal = false;
    }

    const paymentMethods = [
        { id: 'stars' as const, title: 'Telegram Stars', subtitle: 'Оплата внутри Telegram (Карта/Apple Pay)', icon: Star, color: 'text-yellow-400', bg: 'bg-yellow-400/10', border: 'border-yellow-400/20' },
        { id: 'tonconnect' as const, title: 'TON Connect', subtitle: 'USDT в сети TON (Tonkeeper, Wallet)', icon: Wallet, color: 'text-[#0098EA]', bg: 'bg-[#0098EA]/10', border: 'border-[#0098EA]/20' }
    ];
</script>

{#if isOpen}
    <div class="fixed inset-0 z-[110] flex items-center justify-center p-5 pointer-events-auto">
        <div class="absolute inset-0 bg-black/60 backdrop-blur-sm" transition:fade={{ duration: 150 }}></div>

        <div class="relative z-10 w-full bg-tg-bg border border-tg-border rounded-[28px] shadow-2xl flex flex-col overflow-hidden"
             style="max-width: 400px; max-height: 85vh;"
             transition:slide={{ y: 200, duration: 250 }}>

            <!-- Header -->
            <div class="flex items-center px-5 pt-5 pb-3 flex-shrink-0">
                {#if step !== 'methods' && step !== 'success' && step !== 'error'}
                    <button on:click={goBack} class="p-2 -ml-2 bg-tg-card rounded-full text-tg-hint hover:text-tg-text transition-colors active:scale-95">
                        <ArrowLeft size={18} />
                    </button>
                {/if}

                <div class="flex-1 min-w-0 ml-2">
                    <h3 class="text-lg font-bold text-tg-text">
                        {#if step === 'methods'}Выберите способ оплаты
                        {:else if step === 'amount'}Сумма пополнения
                        {:else if step === 'processing_ton'}Подтвердите в кошельке
                        {:else if step === 'success'}Успешно!
                        {:else}Ошибка
                        {/if}
                    </h3>
                </div>

                <button on:click={close} class="p-2 bg-tg-card rounded-full text-tg-hint hover:text-tg-text transition-colors active:scale-95 flex-shrink-0 ml-3">
                    <X size={18} />
                </button>
            </div>

            <div class="h-px bg-tg-border mx-5"></div>

            <!-- Content -->
            <div class="flex-1 min-h-0 overflow-y-auto px-5 py-4">

                {#if step === 'methods'}
                    <div class="space-y-2">
                        {#each paymentMethods as method}
                            <button on:click={() => selectMethod(method.id)}
                                    class="w-full flex items-center gap-4 p-3 rounded-2xl bg-tg-card border border-tg-border hover:bg-tg-card-hover transition-all active:scale-[0.98] text-left">
                                <div class="w-11 h-11 rounded-xl flex items-center justify-center shrink-0 {method.bg} border {method.border}">
                                    <svelte:component this={method.icon} size={20} class="{method.color}" />
                                </div>
                                <div class="flex-1 min-w-0">
                                    <div class="text-[15px] font-semibold text-tg-text truncate">{method.title}</div>
                                    <div class="text-[12px] text-tg-hint truncate mt-0.5">{method.subtitle}</div>
                                </div>
                                <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" class="text-tg-hint shrink-0"><polyline points="9 18 15 12 9 6"></polyline></svg>
                            </button>
                        {/each}
                    </div>

                {:else if step === 'amount'}
                    <div class="space-y-4">
                        <div class="bg-[#0098EA]/5 border border-[#0098EA]/20 rounded-xl p-3 flex items-start gap-3">
                            <AlertTriangle size={18} class="text-[#0098EA] shrink-0 mt-0.5" />
                            <p class="text-xs text-tg-text leading-relaxed">
                                Для оплаты требуется <b>USDT в сети TON</b>. Убедитесь, что на кошельке есть ~0.1 TON для комиссии сети.
                            </p>
                        </div>

                        <div>
                            <label class="text-sm text-tg-hint mb-2 block">Сумма (USDT)</label>
                            <div class="relative">
                                <input type="text" inputmode="numeric" value={amountInput} on:input={handleAmountInput}
                                       class="w-full bg-tg-card border border-tg-border rounded-2xl px-4 py-3 text-2xl font-bold text-tg-text focus:outline-none focus:border-purple-400/50 transition placeholder-tg-hint"
                                       placeholder="10" />
                                <span class="absolute right-4 top-1/2 -translate-y-1/2 text-tg-hint text-sm">USDT</span>
                            </div>
                            <p class="text-xs text-tg-hint mt-2">От 5 до 1000 USDT</p>
                        </div>

                        <div class="grid grid-cols-3 gap-2">
                            {#each [25, 50, 100] as value}
                                <button on:click={() => setQuickAmount(value)}
                                        class="py-2 bg-tg-card border border-tg-border rounded-xl text-sm font-semibold text-tg-text hover:bg-tg-card-hover transition active:scale-95">
                                    {value} USDT
                                </button>
                            {/each}
                        </div>

                        <button on:click={proceedFromAmount} disabled={amount < 5 || amount > 1000}
                                class="w-full py-3 bg-purple-500 hover:bg-purple-600 disabled:bg-tg-card disabled:text-tg-hint disabled:cursor-not-allowed rounded-2xl text-white font-semibold transition active:scale-[0.98]">
                            Перейти к оплате
                        </button>
                    </div>

                {:else if step === 'processing_ton'}
                    <div class="flex flex-col items-center justify-center py-12 space-y-4">
                        <Loader2 class="animate-spin text-[#0098EA]" size={48} />
                        <p class="text-tg-text font-medium text-center">Откройте ваш TON-кошелек<br>и подтвердите транзакцию</p>
                        <p class="text-xs text-tg-hint text-center max-w-[250px]">Отправка {amount} USDT на адрес приложения...</p>
                    </div>

                {:else if step === 'error'}
                    <div class="flex flex-col items-center justify-center py-10 space-y-4 text-center">
                        <div class="w-16 h-16 bg-red-500/10 rounded-full flex items-center justify-center">
                            <X size={32} class="text-red-500" />
                        </div>
                        <h3 class="text-lg font-bold text-tg-text">Оплата отменена</h3>
                        <p class="text-sm text-tg-hint">{errorMessage}</p>
                        <button on:click={() => step = 'amount'} class="px-6 py-2.5 bg-tg-card border border-tg-border rounded-xl text-tg-text font-medium hover:bg-tg-card-hover transition">Попробовать снова</button>
                    </div>

                {:else if step === 'success'}
                    <div class="flex flex-col items-center justify-center py-10 text-center space-y-4">
                        <div class="w-16 h-16 bg-green-500/20 rounded-full flex items-center justify-center">
                            <CheckCircle size={32} class="text-green-500" />
                        </div>
                        <h3 class="text-xl font-bold text-tg-text">Оплата выполнена!</h3>
                        <p class="text-sm text-tg-hint">Транзакция будет проверена и средства зачислены.</p>
                        <button on:click={close} class="w-full py-3.5 bg-tg-card hover:bg-tg-card-hover border border-tg-border rounded-2xl text-tg-text font-semibold transition active:scale-[0.98]">Закрыть</button>
                    </div>
                {/if}
            </div>
        </div>
    </div>
{/if}

<StarsAmountModal isOpen={showStarsModal} on:closed={handleStarsClosed} />
<style>
    .scrollbar-none::-webkit-scrollbar { display: none; }
    .scrollbar-none { -ms-overflow-style: none; scrollbar-width: none; }
</style>