<script lang="ts">
    import { slide, fade } from 'svelte/transition';
    import { AlertTriangle } from 'lucide-svelte';
    import { createEventDispatcher } from 'svelte';
    import WebApp from "@twa-dev/sdk";
    import { dict } from '../i18n/dict';
    import { lang } from '../../stores/multilanguage';

    export let isOpen = false;
    export let title = "Подтверждение";
    export let message = "Вы уверены?";
    export let confirmText = dict[$lang].confirm;
    export let cancelText = dict[$lang].cancel;
    export let isDanger = true;

    const dispatch = createEventDispatcher<{ confirm: void; cancel: void }>();

    function close() {
        isOpen = false;
        dispatch('cancel');
    }

    function handleConfirm() {
        dispatch('confirm');
        isOpen = false;
    }

    function handleCancel() {
        close();
    }

    function handleMenuClick() {
        const tg = (window as any).Telegram?.WebApp;
        if (tg?.HapticFeedback) {
            tg.HapticFeedback.impactOccurred('medium');
        }
    }

</script>

<svelte:body class:overflow-hidden={isOpen} class:touch-none={isOpen} />

{#if isOpen}
    <div class="fixed inset-0 z-[130] flex items-center justify-center p-5 pointer-events-auto">
        <!-- ЗАДНИЙ ФОН -->
        <div
                on:click={handleCancel}
                class="absolute inset-0 bg-black/70 backdrop-blur-sm"
                transition:fade={{ duration: 150 }}
        ></div>

        <!-- ОКНО -->
        <div
                class="relative z-10 w-full max-w-sm bg-tg-bg border border-tg-border rounded-[28px] shadow-2xl flex flex-col overflow-hidden overscroll-none"
                transition:slide={{ y: 40, duration: 250 }}
        >
            <!-- ШАПКА -->
            <div class="flex flex-col items-center px-6 pt-6 pb-2 flex-shrink-0">
                {#if isDanger}
                    <div class="w-12 h-12 rounded-full bg-tg-destructive/10 flex items-center justify-center mb-4">
                        <AlertTriangle size={24} class="text-tg-destructive" />
                    </div>
                {/if}
                <h3 class="text-xl font-bold text-tg-text text-center">{title}</h3>
            </div>

            <!-- КОНТЕНТ -->
            <div class="px-6 py-4 flex-shrink-0">
                <p class="text-sm text-tg-hint text-center leading-relaxed">
                    {message}
                </p>
            </div>

            <!-- Разделитель -->
            <div class="h-px bg-tg-border mx-6"></div>

            <!-- НИЖНИЕ КНОПКИ -->
            <div class="px-6 pb-6 pt-4 flex-shrink-0 flex gap-3">
                <button
                        on:click={() => {
                            handleCancel();
                            handleMenuClick()
                        }} class="flex-1 bg-tg-card text-tg-text font-semibold py-3.5 rounded-2xl flex items-center justify-center gap-2 active:scale-[0.98] transition-all border border-tg-border hover:bg-tg-card-hover"
                >
                    {cancelText}
                </button>
                <button
                        on:click={() => {
                            handleConfirm();
                            handleMenuClick()
                        }} class="flex-1 font-semibold py-3.5 rounded-2xl flex items-center justify-center gap-2 active:scale-[0.98] transition-all shadow-lg hover:brightness-110
                               {isDanger
                                   ? 'bg-tg-destructive text-tg-bg shadow-tg-destructive/20'
                                   : 'bg-tg-button text-tg-button-text shadow-tg-button/20'}"
                >
                    {confirmText}
                </button>
            </div>
        </div>
    </div>
{/if}