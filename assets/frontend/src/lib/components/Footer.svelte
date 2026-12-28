<script>
    import { MessageCirclePlusIcon, MessageCircleMore, Settings2, Images, LayoutGrid } from 'lucide-svelte';
    import { createEventDispatcher } from "svelte";
    import WebApp from "@twa-dev/sdk";

    export let activeTab = 'Explore';

    const dispatch = createEventDispatcher();

    // Вкладки
    const tabs = [
        { label: 'Chats', icon: MessageCircleMore },
        { label: 'CreateChat', icon: MessageCirclePlusIcon },
        { label: 'Menu', icon: LayoutGrid, isCenter: true },
        { label: 'CreateImageSession', icon: Images },
        { label: 'Settings', icon: Settings2 }
    ];

    const hiddenTabs = ['Messenger', 'CreateChat', 'CreateImageSession', 'ProfileEdit', 'CryptoPayment'];

    function handleMenuClick() {
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('light');
    }

    function handleChange(label) {
        dispatch("change", label);
    }
</script>

<div class="fixed bottom-6 left-0 right-0 px-4 z-50 transition-all duration-300 transform
    {hiddenTabs.includes(activeTab) ? 'translate-y-28 opacity-0 pointer-events-none' : 'translate-y-0 opacity-100'}">

    <div class="relative max-w-md mx-auto">

        <!-- Панель футера -->
        <div class="bg-[#121212]/10 backdrop-blur-2xl border border-white/5 rounded-[32px] p-1 flex items-center
         justify-between shadow-2xl shadow-black/20 h-[52px]">
            {#each tabs as tab}
                {@const isTabActive = activeTab === tab.label}

                {#if tab.isCenter}
                    <div class="w-[72px] shrink-0"></div>
                {:else}
                    <button
                            on:click={() => {
                            handleChange(tab.label);
                            handleMenuClick();
                        }}
                            class="flex-1 relative flex flex-col items-center justify-center py-2 px-1 min-w-0 transition-all duration-300 transform active:scale-90"
                    >
                        {#if isTabActive}
                            <div class="absolute -inset-2 bg-[#2481cc]/20 blur-xl rounded-full"></div>
                        {/if}

                        <span class="mb-1 transition-colors {isTabActive ? 'text-[#2481cc]' : 'text-gray-500'}">
                            <svelte:component
                                    this={tab.icon}
                                    size={26}
                                    strokeWidth={isTabActive ? 2.2 : 1.8}
                            />
                        </span>
                    </button>
                {/if}
            {/each}
        </div>

        <!-- Отдельная кнопка Menu поверх панели -->
        {#each tabs as tab}
            {#if tab.isCenter}
                <div class="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 z-10 transform">
                    <button on:click={() => {
                            handleChange(tab.label);
                            handleMenuClick();
                        }} class="w-[64px] h-[64px] rounded-full flex items-center justify-center bg-tg-button/60
                        backdrop-blur-2xl border border-white/25 shadow-2xl shadow-black/20
                        transition-all duration-300 transform active:scale-90"
                    >
                        <svelte:component
                                this={tab.icon}
                                size={28}
                                strokeWidth={2}
                        />
                    </button>
                </div>
            {/if}
        {/each}

    </div>
</div>
