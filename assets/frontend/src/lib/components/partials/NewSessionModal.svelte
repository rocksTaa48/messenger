<script lang="ts">
    import { createEventDispatcher } from 'svelte';
    import { X, MessageCirclePlus, Images } from 'lucide-svelte';
    import { fade, slide } from 'svelte/transition';
    import { dict } from '../../i18n/dict';
    import { lang } from '../../../stores/multilanguage';
    export let isOpen = false;
    const dispatch = createEventDispatcher();

    function close() {
        isOpen = false;
    }

    function handleSelect(type: 'chat' | 'image') {
        triggerHaptic();
        dispatch('select', type);
        close();
    }

    function triggerHaptic() {
        const tg = (window as any).Telegram?.WebApp;
        if (tg?.HapticFeedback) tg.HapticFeedback.impactOccurred('medium');
    }

    const sessionTypes = [
        {
            id: 'chat' as const,
            title: dict[$lang].new_chat,
            subtitle: 'Текстовый диалог с AI-ассистентом',
            icon: MessageCirclePlus,
            color: 'text-[#2481cc]',
            bg: 'bg-[#2481cc]/10',
            border: 'border-[#2481cc]/20'
        },
        {
            id: 'image' as const,
            title: dict[$lang].generate_image,
            subtitle: 'Создание картинок по описанию',
            icon: Images,
            color: 'text-purple-400',
            bg: 'bg-purple-400/10',
            border: 'border-purple-400/20'
        }
    ];
</script>

{#if isOpen}
    <div class="fixed inset-0 z-[110] flex items-center justify-center p-5 pointer-events-auto">
        <div class="absolute inset-0 bg-black/60 backdrop-blur-sm" transition:fade={{ duration: 150 }}></div>

        <div class="relative z-10 w-full bg-tg-bg border border-tg-border rounded-[28px] shadow-2xl flex flex-col overflow-hidden"
             style="max-width: 400px;"
             transition:slide={{ y: 200, duration: 250 }}>

            <!-- Header -->
            <div class="flex items-center px-5 pt-5 pb-3 flex-shrink-0">
                <div class="flex-1 min-w-0">
                    <h3 class="text-lg font-bold text-tg-text">
                        {dict[$lang].new_session}
                    </h3>
                </div>

                <button on:click={close} class="p-2 bg-tg-card rounded-full text-tg-hint hover:text-tg-text transition-colors active:scale-95 flex-shrink-0">
                    <X size={18} />
                </button>
            </div>

            <div class="h-px bg-tg-border mx-5"></div>

            <!-- Content -->
            <div class="flex-1 min-h-0 overflow-y-auto px-5 py-4 scrollbar-none">
                <div class="space-y-2">
                    {#each sessionTypes as session}
                        <button on:click={() => handleSelect(session.id)}
                                class="w-full flex items-center gap-4 p-3 rounded-2xl bg-tg-card border border-tg-border hover:bg-tg-card-hover transition-all active:scale-[0.98] text-left">
                            <div class="w-11 h-11 rounded-xl flex items-center justify-center shrink-0 {session.bg} border {session.border}">
                                <svelte:component this={session.icon} size={20} class="{session.color}" />
                            </div>
                            <div class="flex-1 min-w-0">
                                <div class="text-[15px] font-semibold text-tg-text truncate">{session.title}</div>
                                <div class="text-[12px] text-tg-hint truncate mt-0.5">{session.subtitle}</div>
                            </div>
                            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" class="text-tg-hint shrink-0"><polyline points="9 18 15 12 9 6"></polyline></svg>
                        </button>
                    {/each}
                </div>
            </div>
        </div>
    </div>
{/if}

<style>
    .scrollbar-none::-webkit-scrollbar { display: none; }
    .scrollbar-none { -ms-overflow-style: none; scrollbar-width: none; }
</style>