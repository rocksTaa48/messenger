<script>
    import { MessageCircleMore, Settings2, Plus } from 'lucide-svelte';
    import { createEventDispatcher } from "svelte";
    import WebApp from "@twa-dev/sdk";

    export let activeTab = 'Chats';

    const dispatch = createEventDispatcher();

    // Две боковые кнопки центр занимает "+"
    const tabs = [
        { label: 'Chats', icon: MessageCircleMore },
        { label: 'Settings', icon: Settings2 }
    ];

    const hiddenTabs = ['Messenger', 'CreateChat', 'CreateImageSession', 'ProfileEdit', 'CryptoPayment', 'new_chat', 'inside_chat'];

    function handleMenuClick() {
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('light');
    }

    function handleChange(label) {
        dispatch("change", label);
    }

    function handlePlusClick() {
        handleMenuClick();
        dispatch("openNewSession");
    }
</script>

<div class="fixed bottom-6 left-0 right-0 px-4 z-50 transition-all duration-300 transform
    {hiddenTabs.includes(activeTab) ? 'translate-y-28 opacity-0 pointer-events-none' : 'translate-y-0 opacity-100'}">

    <div class="relative max-w-[260px] mx-auto h-[52px]">

        <!-- Панель футера: две боковые кнопки -->
        <div class="absolute inset-0 bg-tg-card backdrop-blur-2xl border border-white/5 rounded-[32px]
        p-1 flex items-center justify-between shadow-2xl shadow-black/20"
        >
            {#each tabs as tab, i}
                {@const isTabActive = activeTab === tab.label}

                <button on:click={() => { handleChange(tab.label); handleMenuClick(); }}
                        class="flex-1 h-full relative flex items-center justify-center transition-all duration-300
                         transform active:scale-90 {i === 0 ? 'order-1' : 'order-3'}"
                >
                    {#if isTabActive}
                        <div class="absolute -inset-2 bg-[#2481cc]/20 blur-xl rounded-full pointer-events-none"></div>
                    {/if}
                    <span class="transition-colors {isTabActive ? 'text-tg-text' : 'text-gray-500'}">
                    <svelte:component this={tab.icon} size={26} strokeWidth={isTabActive ? 2.2 : 1.8} />
                </span>
                </button>
            {/each}

            <!-- Распорка в центре (order-2) ровно под ширину кнопки "+" + воздух по бокам -->
            <div class="order-2 w-[76px] shrink-0 pointer-events-none"></div>
        </div>

        <!-- Центральная кнопка "+" -->
        <div class="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 z-10">
            <button on:click={handlePlusClick}
                    class="w-[64px] h-[64px] rounded-full flex items-center justify-center bg-tg-button/60 backdrop-blur-2xl
                     border border-white/25 shadow-2xl shadow-black/20 transition-all duration-300 transform active:scale-90
                     active:bg-tg-button"
            >
                <span class="text-tg-text">
                    <Plus size={28} strokeWidth={2.2} />
                </span>
            </button>
        </div>

    </div>
</div>