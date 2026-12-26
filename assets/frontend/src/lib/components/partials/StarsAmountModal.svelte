<script lang="ts">
    import { createEventDispatcher } from 'svelte';
    import { X, Star, ArrowLeft, Loader2 } from 'lucide-svelte';
    import { fade, slide } from 'svelte/transition';
    import { appState } from '../../../stores/socketStore';

    export let isOpen = false;
    const dispatch = createEventDispatcher();

    type Step = 'select' | 'processing' | 'error';
    let step: Step = 'select';
    let errorMessage = '';

    const PACKAGES = [
        { stars: 5, label: '5 звёзд' },
        { stars: 500, label: '500 звёзд' },
        { stars: 1000, label: '1000 звёзд' },
        { stars: 2500, label: '2500 звёзд' },
        { stars: 5000, label: '5000 звёзд' },
        { stars: 10000, label: '10 000 звёзд' },
    ];

    $: paymentStatus = $appState.payment.status;

    async function selectPackage(stars: number) {
        triggerHaptic();
        step = 'processing';
        errorMessage = '';

        try {
            appState.createStarsInvoice(stars);

            await new Promise<void>((resolve, reject) => {
                const unsub = appState.subscribe((state) => {
                    if (state.payment.status === 'waiting' && state.payment.data?.invoice_link) {
                        unsub();
                        resolve();
                    } else if (state.payment.status === 'failed') {
                        unsub();
                        reject(new Error(state.payment.error || 'Ошибка создания инвойса'));
                    }
                });
            });

            const invoiceLink = $appState.payment.data.invoice_link;
            await openTelegramInvoice(invoiceLink);
            dispatch('closed');
        } catch (e: any) {
            errorMessage = e.message || 'Ошибка при оплате';
            step = 'error';
        }
    }

    function openTelegramInvoice(link: string): Promise<void> {
        return new Promise((resolve, reject) => {
            const tg = (window as any)?.Telegram?.WebApp;
            if (!tg) {
                reject(new Error('Не в Telegram'));
                return;
            }

            tg.openInvoice(link, (status: string) => {
                if (status === 'paid') {
                    resolve();
                } else {
                    reject(new Error('Оплата не завершена'));
                }
            });
        });
    }

    function triggerHaptic() {
        const tg = (window as any).Telegram?.WebApp;
        if (tg?.HapticFeedback) tg.HapticFeedback.impactOccurred('medium');
    }

    function close() {
        isOpen = false;
        step = 'select';
        errorMessage = '';
        appState.resetPaymentState();
        dispatch('closed');
    }
</script>

{#if isOpen}
    <div class="fixed inset-0 z-[120] flex items-center justify-center p-5 pointer-events-auto">
        <div class="absolute inset-0 bg-black/60 backdrop-blur-sm" transition:fade={{ duration: 150 }}></div>

        <div class="relative z-10 w-full bg-tg-bg border border-tg-border rounded-[28px] shadow-2xl flex flex-col overflow-hidden"
             style="max-width: 400px; max-height: 85vh;"
             transition:slide={{ y: 200, duration: 250 }}>

            <!-- Header -->
            <div class="flex items-center px-5 pt-5 pb-3 flex-shrink-0">
                {#if step !== 'select'}
                    <button on:click={() => step = 'select'} class="p-2 -ml-2 bg-tg-card rounded-full text-tg-hint hover:text-tg-text transition-colors active:scale-95">
                        <ArrowLeft size={18} />
                    </button>
                {/if}

                <div class="flex-1 min-w-0 ml-2">
                    <h3 class="text-lg font-bold text-tg-text">
                        {#if step === 'select'}Оплата звёздами
                        {:else if step === 'processing'}Обработка...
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

                {#if step === 'select'}
                    <div class="space-y-3">
                        {#each PACKAGES as pkg}
                            <button on:click={() => selectPackage(pkg.stars)}
                                    class="w-full flex items-center gap-4 p-4 rounded-2xl bg-tg-card border border-tg-border hover:bg-tg-card-hover transition-all active:scale-[0.98] text-left">
                                <div class="w-12 h-12 rounded-xl flex items-center justify-center shrink-0 bg-yellow-400/10 border border-yellow-400/20">
                                    <Star size={22} class="text-yellow-400" />
                                </div>
                                <div class="flex-1 min-w-0">
                                    <div class="text-[16px] font-semibold text-tg-text">{pkg.label}</div>
                                    <div class="text-[12px] text-tg-hint mt-0.5">
                                        {pkg.stars === 5 ? 'Тестовый пакет' :
                                            pkg.stars === 500 ? 'Стартовый пакет' :
                                                pkg.stars === 1000 ? 'Популярный выбор' :
                                                    pkg.stars === 2500 ? 'Выгодно' :
                                                        pkg.stars === 5000 ? 'Оптимально' : 'Максимум'}
                                    </div>
                                </div>
                            </button>
                        {/each}
                    </div>

                {:else if step === 'processing'}
                    <div class="flex flex-col items-center justify-center py-12 space-y-4">
                        <Loader2 class="animate-spin text-yellow-400" size={48} />
                        <p class="text-tg-text font-medium text-center">Создаём инвойс...</p>
                        <p class="text-xs text-tg-hint text-center">Откроем окно оплаты в Telegram</p>
                    </div>

                {:else if step === 'error'}
                    <div class="flex flex-col items-center justify-center py-10 space-y-4 text-center">
                        <div class="w-16 h-16 bg-red-500/10 rounded-full flex items-center justify-center">
                            <X size={32} class="text-red-500" />
                        </div>
                        <h3 class="text-lg font-bold text-tg-text">Ошибка</h3>
                        <p class="text-sm text-tg-hint">{errorMessage}</p>
                        <button on:click={() => step = 'select'} class="px-6 py-2.5 bg-tg-card border border-tg-border rounded-xl text-tg-text font-medium hover:bg-tg-card-hover transition">
                            Попробовать снова
                        </button>
                    </div>
                {/if}
            </div>
        </div>
    </div>
{/if}