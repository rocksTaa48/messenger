<script lang="ts">
    import { createEventDispatcher } from 'svelte';
    import { X, Wallet, Star, CreditCard, Loader2, Copy, Check, CheckCircle, AlertTriangle, QrCode, ArrowLeft } from 'lucide-svelte';
    import { fade, slide } from 'svelte/transition';
    import QRCode from 'qrcode';
    import { appState } from '../../../stores/socketStore';
    import { payWithTonConnect } from '../../tma/tonconnect_testnet';

    export let isOpen = false;
    const dispatch = createEventDispatcher();

    type Step = 'methods' | 'amount' | 'network' | 'wallet' | 'processing_ton' | 'success' | 'error';
    let step: Step = 'methods';
    let currentMethod: 'stars' | 'tonconnect' | 'clusterpay' = 'stars';

    let amount: number = 10;
    let amountInput: string = '10';
    let selectedNetwork: string = '';
    let selectedWallet: WalletId | null = null;
    let qrDataUrl: string = '';
    let copied: boolean = false;
    let copiedAmount: boolean = false;
    let deepLinkUrl: string = '';
    let showQr: boolean = false;
    let errorMessage: string = '';

    $: paymentStatus = $appState.payment.status;
    $: paymentData = $appState.payment.data;

    // Реактивный переход для мультичейн пайплайна
    $: if (paymentStatus === 'waiting' && paymentData && step === 'network') {
        step = 'wallet';
        const qrSource = paymentData.payment_url || paymentData.address;
        if (qrSource) generateQR(qrSource);
    }
    $: if (paymentStatus === 'completed' && step !== 'success') {
        step = 'success';
    }

    // ==========================================
    // МУЛЬТИЧЕЙН КОНФИГ (Без изменений, работает на чистом JS)
    // ==========================================
    type WalletId = 'metamask' | 'trust' | 'bitget';
    type NetworkConfig = {
        id: string; name: string; emoji: string; fee: string; gasToken: string;
        chainId: number | null; contract: string; decimals: number; scheme: 'evm' | 'tron';
        bitgetChain: string; trustCoinId: number; wallets: WalletId[];
    };

    const NETWORK_CONFIGS: Record<string, NetworkConfig> = {
        poly: { id: 'poly', name: 'Polygon', emoji: '🟣', fee: '~$0.01', gasToken: 'POL', chainId: 137, contract: '0xc2132D05D31c914a87C6611C10748AEb04B58e8F', decimals: 6, scheme: 'evm', bitgetChain: 'matic', trustCoinId: 60, wallets: ['metamask', 'trust', 'bitget'] },
        bep20: { id: 'bep20', name: 'BNB Smart Chain', emoji: '🟢', fee: '~$0.001', gasToken: 'BNB', chainId: 56, contract: '0x55d398326f99059fF775485246999027B3197955', decimals: 18, scheme: 'evm', bitgetChain: 'bnb', trustCoinId: 60, wallets: ['metamask', 'trust', 'bitget'] },
        arb: { id: 'arb', name: 'Arbitrum', emoji: '🔷', fee: '~$0.1', gasToken: 'ETH', chainId: 42161, contract: '0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9', decimals: 6, scheme: 'evm', bitgetChain: 'arbitrum', trustCoinId: 60, wallets: ['metamask', 'trust', 'bitget'] },
        trc20: { id: 'trc20', name: 'Tron', emoji: '🔵', fee: '~$0.02', gasToken: 'TRX', chainId: null, contract: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t', decimals: 6, scheme: 'tron', bitgetChain: 'trx', trustCoinId: 195, wallets: ['trust', 'bitget'] },
    };

    const WALLET_LABELS: Record<WalletId, { name: string; emoji: string }> = {
        metamask: { name: 'MetaMask', emoji: '🦊' },
        trust:    { name: 'Trust',    emoji: '🛡️' },
        bitget:   { name: 'Bitget',   emoji: '🔵' },
    };

    function toAtomicUnits(amt: number | string, decimals: number): string {
        const str = typeof amt === 'number' ? amt.toString() : String(amt);
        const parts = str.split('.');
        const whole = (parts[0] || '0').replace(/^0+(?=\d)/, '') || '0';
        const frac = (parts[1] || '').slice(0, decimals).padEnd(decimals, '0');
        return (whole + frac).replace(/^0+(?=\d)/, '') || '0';
    }

    function buildDeepLink(networkId: string, walletId: WalletId, recipient: string, amt: number | string): string {
        const cfg = NETWORK_CONFIGS[networkId];
        if (!cfg || !recipient) return '';
        const atomic = toAtomicUnits(amt, cfg.decimals);
        const human = typeof amt === 'number' ? amt.toString() : String(amt);

        if (walletId === 'metamask' && cfg.scheme === 'evm') {
            return `https://link.metamask.io/send/${cfg.contract}@${cfg.chainId}/transfer?address=${recipient}&uint256=${atomic}`;
        }
        if (walletId === 'trust') {
            return `https://link.trustwallet.com/send?asset=c${cfg.trustCoinId}_t${cfg.contract}&address=${recipient}&amount=${human}`;
        }
        if (walletId === 'bitget') {
            return `https://bkcode.vip?action=send&chain=${cfg.bitgetChain}&contract=${cfg.contract}&to=${recipient}&amount=${human}`;
        }
        return '';
    }

    function openInWallet() {
        if (!deepLinkUrl) return;
        const tg = (window as any)?.Telegram?.WebApp;
        if (tg?.openLink) tg.openLink(deepLinkUrl);
        else window.open(deepLinkUrl, '_blank');
    }

    // ==========================================
    // УПРАВЛЕНИЕ СОСТОЯНИЕМ
    // ==========================================
    function close() {
        isOpen = false;
        appState.resetPaymentState();
        resetLocalState();
    }

    function resetLocalState() {
        step = 'methods';
        currentMethod = 'stars';
        amount = 10; amountInput = '10';
        selectedNetwork = ''; selectedWallet = null;
        qrDataUrl = ''; deepLinkUrl = '';
        copied = false; copiedAmount = false; showQr = false; errorMessage = '';
    }

    function goBack() {
        if (step === 'amount') step = 'methods';
        else if (step === 'network') { step = 'amount'; appState.resetPaymentState(); }
        else if (step === 'wallet') {
            step = 'network'; appState.resetPaymentState();
            selectedWallet = null; deepLinkUrl = ''; qrDataUrl = ''; showQr = false; copiedAmount = false;
        }
        else if (step === 'processing_ton' || step === 'error') step = 'amount';
    }

    function selectMethod(method: 'stars' | 'tonconnect' | 'clusterpay') {
        triggerHaptic();
        if (method === 'stars') {
            close();
            dispatch('pay', { method });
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
        amount = value; amountInput = value.toString();
    }

    async function proceedFromAmount() {
        if (amount < 5 || amount > 1000) return;
        triggerHaptic();

        if (currentMethod === 'tonconnect') {
            step = 'processing_ton';
            try {
                // Создаем инвойс на бэке
                appState.createTonInvoice(amount);

                // Бэк должен вернуть order_id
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

                // Вызываем TonConnect с order_id
                await payWithTonConnect(amount, orderId);

                step = 'success';
            } catch (error: any) {
                errorMessage = error.message || 'Ошибка при оплате';
                step = 'error';
            }
        } else if (currentMethod === 'clusterpay') {
            step = 'network';
        }
    }

    async function generateQR(content: string) {
        qrDataUrl = await QRCode.toDataURL(content, { width: 280, margin: 2, color: { dark: '#a855f7', light: '#ffffff' } });
    }

    function selectNetwork(network: string) {
        triggerHaptic();
        selectedNetwork = network;
        selectedWallet = null;
        appState.createPaymentInvoice(amount, network);
    }

    async function handleWalletTap(walletId: WalletId) {
        triggerHaptic();
        if (!paymentData?.address || !selectedNetwork) return;
        selectedWallet = walletId;
        const amt = paymentData.exact_amount ?? amount;
        deepLinkUrl = buildDeepLink(selectedNetwork, walletId, paymentData.address, amt);
        if (deepLinkUrl) {
            await generateQR(deepLinkUrl);
            openInWallet();
        }
    }

    function toggleQr() { showQr = !showQr; }

    async function copyAddress() {
        if (paymentData?.address) {
            await navigator.clipboard.writeText(paymentData.address);
            copied = true; setTimeout(() => copied = false, 2000);
        }
    }

    async function copyAmount() {
        const amt = paymentData?.exact_amount ?? amount;
        if (amt != null) {
            await navigator.clipboard.writeText(String(amt));
            copiedAmount = true; setTimeout(() => copiedAmount = false, 2000);
        }
    }

    function triggerHaptic() {
        const tg = (window as any).Telegram?.WebApp;
        if (tg?.HapticFeedback) tg.HapticFeedback.impactOccurred('medium');
    }

    const paymentMethods = [
        { id: 'stars' as const, title: 'Telegram Stars', subtitle: 'Оплата внутри Telegram (Карта/Apple Pay)', icon: Star, color: 'text-yellow-400', bg: 'bg-yellow-400/10', border: 'border-yellow-400/20' },
        { id: 'tonconnect' as const, title: 'TON Connect', subtitle: 'USDT в сети TON (Tonkeeper, Wallet)', icon: Wallet, color: 'text-[#0098EA]', bg: 'bg-[#0098EA]/10', border: 'border-[#0098EA]/20' },
        { id: 'clusterpay' as const, title: 'Криптовалюта (USDT)', subtitle: 'Polygon, BSC, Arbitrum, Tron', icon: CreditCard, color: 'text-purple-400', bg: 'bg-purple-400/10', border: 'border-purple-400/20' }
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
                        {:else if step === 'network'}Выберите сеть
                        {:else if step === 'wallet'}Оплата USDT
                        {:else if step === 'processing_ton'}Подтвердите в кошельке
                        {:else if step === 'success'}Успешно!
                        {:else}Ошибка
                        {/if}
                    </h3>
                    {#if step === 'wallet' && selectedNetwork}
                        <p class="text-xs text-tg-hint mt-0.5">
                            {NETWORK_CONFIGS[selectedNetwork]?.name} · {paymentData?.exact_amount ?? amount} USDT
                        </p>
                    {/if}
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
                        {#if currentMethod === 'tonconnect'}
                            <div class="bg-[#0098EA]/5 border border-[#0098EA]/20 rounded-xl p-3 flex items-start gap-3">
                                <AlertTriangle size={18} class="text-[#0098EA] shrink-0 mt-0.5" />
                                <p class="text-xs text-tg-text leading-relaxed">
                                    Для оплаты требуется <b>USDT в сети TON</b>. Убедитесь, что на кошельке есть ~0.1 TON для комиссии сети.
                                </p>
                            </div>
                        {/if}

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
                            {currentMethod === 'tonconnect' ? 'Перейти к оплате' : 'Выбрать сеть'}
                        </button>
                    </div>

                {:else if step === 'network'}
                    <div class="space-y-2">
                        {#if paymentStatus === 'creating'}
                            <div class="flex flex-col items-center justify-center py-10">
                                <Loader2 class="animate-spin text-purple-400 mb-3" size={32} />
                                <p class="text-sm text-tg-hint">Создаем инвойс...</p>
                            </div>
                        {:else if paymentStatus === 'failed'}
                            <div class="p-4 bg-tg-destructive/10 border border-tg-destructive/25 rounded-2xl text-center">
                                <p class="text-sm text-tg-destructive mb-3">{paymentData?.error || 'Ошибка создания инвойса'}</p>
                                <button on:click={() => appState.resetPaymentState()} class="px-4 py-2 bg-tg-destructive/15 hover:bg-tg-destructive/25 rounded-xl text-sm text-tg-text transition">Попробовать снова</button>
                            </div>
                        {:else}
                            {#each Object.values(NETWORK_CONFIGS) as network}
                                <button on:click={() => selectNetwork(network.id)}
                                        class="w-full flex items-center gap-4 p-3 rounded-2xl bg-tg-card border border-tg-border hover:bg-tg-card-hover transition-all active:scale-[0.98] text-left">
                                    <div class="w-11 h-11 rounded-xl flex items-center justify-center shrink-0 bg-tg-card-hover border border-tg-border text-2xl">{network.emoji}</div>
                                    <div class="flex-1 min-w-0">
                                        <div class="text-[15px] font-semibold text-tg-text truncate">{network.name}</div>
                                        <div class="text-[12px] text-tg-hint truncate mt-0.5">Комиссия {network.fee}</div>
                                    </div>
                                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" class="text-tg-hint shrink-0"><polyline points="9 18 15 12 9 6"></polyline></svg>
                                </button>
                            {/each}
                        {/if}
                    </div>

                {:else if step === 'wallet'}
                    {@const cfg = NETWORK_CONFIGS[selectedNetwork]}
                    <div class="space-y-3">
                        {#if cfg}
                            <div>
                                <p class="text-xs text-tg-hint mb-2">Открыть в кошельке</p>
                                <div class="grid grid-cols-3 gap-2">
                                    {#each cfg.wallets as walletId}
                                        {@const w = WALLET_LABELS[walletId]}
                                        <button on:click={() => handleWalletTap(walletId)}
                                                class="flex flex-col items-center justify-center gap-1.5 py-3 rounded-2xl border transition-all active:scale-95
                                                    {selectedWallet === walletId ? 'bg-purple-500/15 border-purple-400/40' : 'bg-tg-card border-tg-border hover:bg-tg-card-hover'}">
                                            <span class="text-2xl leading-none">{w.emoji}</span>
                                            <span class="text-[11px] text-tg-text font-medium truncate w-full text-center px-1">{w.name}</span>
                                        </button>
                                    {/each}
                                </div>
                            </div>

                            <button on:click={copyAmount} class="w-full bg-tg-card border border-tg-border rounded-2xl p-3 text-left hover:bg-tg-card-hover transition active:scale-[0.98]">
                                <p class="text-xs text-tg-hint mb-1">Сумма к отправке · нажмите, чтобы скопировать</p>
                                <div class="flex items-center justify-between">
                                    <p class="text-xl font-bold text-tg-text">{paymentData?.exact_amount ?? amount} USDT</p>
                                    {#if copiedAmount}<Check size={18} class="text-green-600 dark:text-green-400" />{:else}<Copy size={18} class="text-tg-hint" />{/if}
                                </div>
                            </button>

                            <div class="bg-tg-card border border-tg-border rounded-2xl p-3">
                                <p class="text-xs text-tg-hint mb-1">Адрес кошелька</p>
                                <div class="flex items-center gap-2">
                                    <p class="text-sm text-tg-text font-mono truncate flex-1">{paymentData?.address || '...'}</p>
                                    <button on:click={copyAddress} class="p-2 bg-tg-card-hover rounded-lg hover:bg-tg-card-active transition active:scale-95 shrink-0">
                                        {#if copied}<Check size={16} class="text-green-600 dark:text-green-400" />{:else}<Copy size={16} class="text-tg-hint" />{/if}
                                    </button>
                                </div>
                            </div>

                            <button on:click={toggleQr} class="w-full py-2.5 bg-tg-card border border-tg-border rounded-2xl text-sm text-tg-text font-medium hover:bg-tg-card-hover transition active:scale-[0.98] flex items-center justify-center gap-2">
                                <QrCode size={16} />{showQr ? 'Скрыть QR-код' : 'Показать QR'}
                            </button>

                            {#if showQr}
                                <div class="bg-white rounded-2xl p-4 border border-tg-border flex justify-center">
                                    {#if qrDataUrl}<img src={qrDataUrl} alt="QR Code" class="w-[240px] h-[240px] rounded-lg" />{:else}<Loader2 class="animate-spin text-purple-400" size={40} />{/if}
                                </div>
                            {/if}

                            <div class="bg-yellow-500/10 border border-yellow-500/20 rounded-xl p-3">
                                <p class="text-xs text-yellow-600 dark:text-yellow-400">⚠️ Для газа в сети {cfg.name} нужен {cfg.gasToken}. Без него транзакция не пройдёт.</p>
                            </div>
                        {/if}

                        {#if paymentStatus === 'completed'}
                            <div class="flex items-center justify-center gap-1.5 text-green-600 dark:text-green-400 text-sm pt-1">
                                <CheckCircle size={16} /> Оплата получена
                            </div>
                        {:else if paymentStatus === 'waiting'}
                            <div class="flex items-center justify-center gap-2 text-tg-hint text-xs pt-1">
                                <Loader2 size={12} class="animate-spin" /> Ожидаем поступление средств...
                            </div>
                        {/if}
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
                        <h3 class="text-xl font-bold text-tg-text">Оплата прошла!</h3>
                        <p class="text-sm text-tg-hint">Средства успешно зачислены на ваш баланс.</p>
                        <button on:click={close} class="w-full py-3.5 bg-tg-card hover:bg-tg-card-hover border border-tg-border rounded-2xl text-tg-text font-semibold transition active:scale-[0.98]">Закрыть</button>
                    </div>
                {/if}
            </div>
        </div>
    </div>
{/if}

<style>
    .scrollbar-none::-webkit-scrollbar { display: none; }
    .scrollbar-none { -ms-overflow-style: none; scrollbar-width: none; }
</style>