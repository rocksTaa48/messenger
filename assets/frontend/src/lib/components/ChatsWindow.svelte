<script lang="ts">
    import {
        Search,
        X,
        Plus,
        Folder,
        FolderX,
        Trash2,
        Pencil,
        Pin,
        PinOff,
        Zap,
        Settings,
        Files,
        FolderPlus, Folders
    } from 'lucide-svelte';
    import AddCategoryModal from './AddCategoryModal.svelte';
    import Chat from "./partials/Chat.svelte";
    import ChatContextMenu from './ChatContextMenu.svelte';
    import ChatsFoldersModal from './ChatsFoldersModal.svelte';
    import ConfirmModal from './ConfirmModal.svelte'
    import { createEventDispatcher } from 'svelte';
    import { appState } from '../../stores/socketStore';
    import { longPress } from '../actions/longPress';
    import RenameModal from './RenameModal.svelte'
    import WebApp from "@twa-dev/sdk";
    import {onMount, onDestroy} from "svelte";
    import HintToast from "./partials/HintToast.svelte";

    const dispatch = createEventDispatcher<{ selectChat: any }>();

    $: activeCategoryId = $appState.nav_context.params?.group_id || null


    let isLoadingMore = false;

    $: if ($appState?.chats_list) {
        isLoadingMore = false;
    }

    let sentinelRef: HTMLDivElement;
    let observer: IntersectionObserver;

    // В onMount (если он есть) или создай новый onMount
    onMount(() => {
        observer = new IntersectionObserver(
            (entries) => {
                if (entries[0].isIntersecting && $appState?.has_more_chats && !isLoadingMore) {
                    isLoadingMore = true;
                    appState.send("chat:load_more_chats", {group_id: activeCategoryId});
                }
            },
            {
                rootMargin: '100px',
                threshold: 0.1
            }
        );

        return () => {
            if (observer) observer.disconnect();
        };
    });

    // Обновляем observer при изменении sentinel
    $: if (sentinelRef && $appState?.has_more_chats) {
        observer?.observe(sentinelRef);
    }

    let isSearchOpen = false;
    let searchQuery = "";
    let isModalOpen = false;
    let isFoldersModalOpen = false;
    let folderModalChatId: string | null = null;
    let folderModalChatTitle = '';

    $: if (isSearchOpen) {
        appState.send("chat:click_search_chats", { query: searchQuery });
    }

    function handleAddCategory(event: CustomEvent<string>) {
        const name = event.detail;
        appState.send("category:add", { name });
    }

    function scrollActiveIntoView(node, isActive) {
        const performScroll = (active) => {
            if (active) {
                setTimeout(() => {
                    node.scrollIntoView({
                        behavior: 'smooth',
                        block: 'nearest',
                        inline: 'center'
                    });
                }, 50);
            }
        };
        performScroll(isActive);
        return {
            update(newIsActive) {
                performScroll(newIsActive);
            }
        };
    }

    // Секция КОНТЕКСТНОГО МЕНЮ ДЛЯ КОНКРЕТНОГО ЧАТА
    let isContextMenuOpen = false;
    let contextMenuChatTitle = '';
    let contextMenuActions: any[] = [];
    let wasChatLongPress = false;

    function showContextMenu(chat: any) {
        // Haptic при появлении меню
        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('medium');

        contextMenuChatTitle = chat.name || chat.title || 'Без названия';

        const isOnSpecificFolder = activeCategoryId && activeCategoryId !== null;


        contextMenuActions = [
            {
                id: 'folder',
                label: isOnSpecificFolder ? 'Убрать из папки' : 'Переместить в папку',
                icon: isOnSpecificFolder ? FolderX : Folder,
                isDanger: isOnSpecificFolder,
                onClick: () => {
                    if (isOnSpecificFolder) {
                        // Убираем из папки
                        appState.send("chat:click_update_chat_group", {
                            chat_id: chat.id?.toString(),
                            group_id: activeCategoryId,
                            action: "remove"
                        });
                        isContextMenuOpen = false;
                    } else {
                        // Открываем модалку выбора папки
                        folderModalChatId = chat.id?.toString() || null;
                        folderModalChatTitle = chat.name || chat.title || 'Без названия';
                        isContextMenuOpen = false;
                        isFoldersModalOpen = true;
                    }
                }
            },
            {
                id: 'pin',
                label: chat.is_pinned ? 'Открепить' : 'Закрепить',
                icon: chat.is_pinned ? PinOff : Pin,
                isDanger: chat.is_pinned, // Красная кнопка, если уже закреплен
                onClick: () => {
                    console.log(chat.is_pinned ? 'Unpinning chat:' : 'Pinning chat:', chat.id);

                    // Отправляем универсальный тоггл на умный бэкенд
                    appState.send("chat:click_update_chat", {
                        chat_id: chat.id?.toString(),
                        group_id: activeCategoryId || null,
                        action: "toggle_pin"
                    });

                    isContextMenuOpen = false;
                }
            },
            {
                id: 'rename',
                label: 'Переименовать',
                icon: Pencil,
                onClick: () => {
                    console.log('Rename chat:', chat.id);
                    isGroupContextMenuOpen = false;

                    // Настраиваем и открываем модалку переименования
                    renameItemId = chat.id.toString();
                    renameCurrentTitle = chat.title;
                    renameEventKey = "chat_id";
                    renameModalTitle = 'Переименовать чат';
                    renameEventType = 'chat:click_update_chat';
                    renameEventCode = "update_title";
                    renameExtraParams = { group_id: activeCategoryId || null };
                    isRenameModalOpen = true;
                }
            },
            {
                id: 'delete',
                label: 'Удалить чат',
                icon: Trash2,
                isDanger: true,
                onClick: () => {
                    isContextMenuOpen = false;
                    pendingDeleteAction = () => {
                        const payload = activeCategoryId !== null
                            ? { chat_id: chat.id, group_id: activeCategoryId, action: "delete" }
                            : { chat_id: chat.id, action: "delete"};
                        appState.send("chat:click_update_chat", payload);
                    };
                    deleteModalTitle = 'Удалить чат?';
                    deleteModalMessage = 'Вы уверены, что хотите удалить этот чат? Это действие нельзя отменить.';
                    deleteModalConfirmText = 'Удалить';
                    isDeleteModalOpen = true;
                }
            }
        ];

        isContextMenuOpen = true;
    }

    function handleChatLongPress(event: CustomEvent) {
        const { chat } = event.detail;
        showContextMenu(chat);
    }

    // Секция КОНТЕКСТНОЕ МЕНЮ ДЛЯ ПАПОК ЧАТОВ

    let isGroupContextMenuOpen = false;
    let groupContextMenuTitle = '';
    let groupContextMenuActions: any[] = [];

    $: if (!isGroupContextMenuOpen) wasGroupLongPress = false;
    $: if (!isContextMenuOpen) wasChatLongPress = false;

    // Флаг для защиты от перехода в папку после долгого нажатия
    let wasGroupLongPress = false;

    function handleGroupLongPress(event: CustomEvent, group: any) {
        wasGroupLongPress = true; // Блокируем последующий клик

        if (WebApp.HapticFeedback) WebApp.HapticFeedback.impactOccurred('medium');

        groupContextMenuTitle = group.title || 'Папка';

        groupContextMenuActions = [
            {
                id: 'rename',
                label: 'Переименовать',
                icon: Pencil,
                onClick: () => {
                    isGroupContextMenuOpen = false;

                    // Настраиваем и открываем модалку переименования
                    renameItemId = group.id;
                    renameCurrentTitle = group.title;
                    renameEventKey = "group_id";
                    renameModalTitle = 'Переименовать папку';
                    renameEventType = 'chat:click_update_group';
                    renameEventCode = "update_title";
                    isRenameModalOpen = true;
                }
            },
            {
                id: 'delete',
                label: 'Удалить папку',
                icon: Trash2,
                isDanger: true,

                onClick: () => {
                    isContextMenuOpen = false;
                    pendingDeleteAction = () => {
                        appState.send("chat:click_remove_group", { group_id: group.id, action: "remove" });
                    };
                    deleteModalTitle = 'Удалить папку?';
                    deleteModalMessage = 'Вы уверены, что хотите удалить папку? Чаты не удалятся!';
                    deleteModalConfirmText = 'Удалить';
                    isDeleteModalOpen = true;
                }
            }
        ];

        isGroupContextMenuOpen = true;
    }

    function handleGroupClick(group: any) {
        // Если только что был long press, игнорируем клик и сбрасываем флаг
        if (wasGroupLongPress) {
            wasGroupLongPress = false;
            return;
        }

        // Обычный быстрый клик — навигация
        appState.goTo({
            screen: 'chats',
            params: { group_id: group.id }
        });
    }

    // Реактивно скроллим активную вкладку при любом изменении списка групп
    $: if ($appState.groups && activeCategoryId !== null) {
        // Небольшая задержка, чтобы DOM успел перерисоваться
        setTimeout(() => {
            const activeButton = document.querySelector(`[data-group-id="${activeCategoryId}"]`);
            if (activeButton) {
                activeButton.scrollIntoView({
                    behavior: 'smooth',
                    block: 'nearest',
                    inline: 'center'
                });
            }
        }, 50);
    }

    // Переименование модалка

    let isRenameModalOpen = false;
    let renameItemId: string | null = null;
    let renameCurrentTitle = '';
    let renameModalTitle = 'Переименовать папку';
    let renameEventType: string;
    let renameEventCode: string;
    let renameEventKey: string;
    let renameExtraParams: Record<string, any> = {};

    // Подтверждение модалка
    let isDeleteModalOpen = false;
    let deleteModalTitle = "";
    let deleteModalMessage = "";
    let deleteModalConfirmText = "Удалить";
    let pendingDeleteAction: (() => void) | null = null;

</script>

<div class="flex flex-col h-full w-full bg-[#0f0f0f] rounded-[24px] p-2 text-white font-sans border border-white/5 shadow-2xl overflow-hidden">

    <!-- ЗАГОЛОВОК ОКНА -->
    <div class="px-2 pt-2 select-none">
        <!-- ВЕРХНЯЯ ПАНЕЛЬ: ЗАГОЛОВОК / ПОИСК -->
        <div class="flex items-center justify-between mb-2 h-10">
            {#if !isSearchOpen}
                <button
                        on:click={() => isModalOpen = true}
                        class="w-10 h-10 text-gray-400 hover:text-[#2481cc] transition-colors border-b-2 border-transparent pb-1 transition-transform active:scale-95"
                >
                    <FolderPlus size={22} />
                </button>
            {:else}
                <div class="w-10"></div>
            {/if}

            {#if !isSearchOpen}
                <p class="text-[28px] font-semibold tracking-tight text-gray-900 dark:text-white transition-opacity duration-200">
                    Chats
                </p>
            {:else}
                <div class="flex-1 relative mx-2 transition-all duration-300">
                    <span class="absolute inset-y-0 left-0 flex items-center pl-3 pointer-events-none text-gray-400 dark:text-gray-500">
                        <Search size={16} />
                    </span>
                    <input
                            type="text"
                            bind:value={searchQuery}
                            placeholder="Search chats..."
                            class="w-full pl-9 pr-8 py-1.5 bg-gray-100 dark:bg-[#242f3d] rounded-xl text-sm focus:outline-none placeholder-gray-400 dark:placeholder-gray-500 text-white border border-transparent focus:border-[#2481cc]/30"
                    />
                    {#if searchQuery.length > 0}
                        <button
                                on:click={() => searchQuery = ""}
                                class="absolute inset-y-0 right-0 flex items-center pr-2.5 text-gray-400 hover:text-white"
                        >
                            <X size={14} />
                        </button>
                    {/if}
                </div>
            {/if}

            <button on:click={() => {
                        isSearchOpen = !isSearchOpen;
                        if (!isSearchOpen) {
                            searchQuery = "";
                            if (activeCategoryId === null) {
                                appState.goTo({ screen: 'chats' });
                            } else {
                                appState.goTo({ screen: 'chats', params: { group_id: activeCategoryId } });
                            }
                        }
                    }}
                    class="text-[#2481cc] hover:opacity-80 transition-opacity p-1 transition-transform active:scale-95"
            >
                {#if !isSearchOpen}
                    <Search size={22} />
                {:else}
                    <span class="text-sm font-normal">Cancel</span>
                {/if}
            </button>
        </div>
    </div>

    <!-- ПРОКРУЧИВАЕМЫЙ КОНТЕЙНЕР С ЧАТАМИ -->
    <div class="flex-1 overflow-y-auto pb-24 scrollbar-none space-y-2 px-2 w-full relative">

        <!-- ЛЕНТА ПАПОК -->
        <div class="sticky top-0 z-10 -mx-2 px-1 py-1 mb-2">
            <div class="rounded-[32px] overflow-hidden border border-white/5 bg-[#121212]/10 backdrop-blur-2xl">
                <div class="flex items-center gap-2 overflow-x-auto whitespace-nowrap scrollbar-none px-3 py-2 touch-pan-x">
                    <!-- КНОПКА ALL -->
                    <button
                            class="h-8 px-4 rounded-full text-[13px] font-medium transition-all duration-200 flex items-center justify-center select-none active:scale-95 shrink-0
                        {activeCategoryId === null
                            ? 'bg-white/10 text-white backdrop-blur-2xl'
                            : 'text-gray-400 hover:text-gray-200 hover:bg-white/5'}"
                            on:click={() => appState.goTo({ screen: 'chats' })}
                    >
                        All
                    </button>

                    <!-- ДИНАМИЧЕСКИЕ ГРУППЫ -->
                    {#if $appState && $appState.groups}
                        {#each $appState.groups as group (group.id)}
                            {@const isActive = activeCategoryId === group.id}

                            <button
                                    data-group-id={group.id}
                                    use:longPress={{ duration: 500, callback: (e) => handleGroupLongPress(e, group) }}
                                    use:scrollActiveIntoView={isActive}
                                    on:click={() => handleGroupClick(group)}
                                    class="h-8 px-4 rounded-full text-[13px] font-medium transition-all duration-200 flex items-center justify-center select-none active:scale-95 shrink-0
                                {isActive
                                    ? 'bg-white/10 text-white backdrop-blur-2xl'
                                    : 'text-gray-400 hover:text-gray-200 hover:bg-white/5'}"
                            >
                                {group.title}
                            </button>
                        {/each}
                    {/if}
                </div>
            </div>
        </div>

        <!-- СПИСОК ЧАТОВ -->
        {#if $appState && $appState.chats_list}
            {#each $appState.chats_list as chat (chat.id)}
                <Chat {chat} on:chatLongPress={handleChatLongPress} />
            {/each}

            <!-- Триггер для подгрузки -->
            {#if $appState?.has_more_chats}
                <div
                        bind:this={sentinelRef}
                        class="w-full h-2"
                >
                    {#if isLoadingMore}
                        <div class="w-full text-center py-4 text-xs text-slate-500 animate-pulse">
                            Подгружаем старые чаты...
                        </div>
                    {:else}
                        <div class="w-full text-center py-4 text-[10px] text-gray-600">
                            ⬇️ Прокрутите для загрузки
                        </div>
                    {/if}
                </div>
            {:else if $appState.chats_list.length > 0}
                <div class="w-full text-center py-4 text-[10px] text-gray-600">
                    📦 Все чаты загружены
                </div>
            {/if}
        {:else}
            <p class="text-center text-xs text-slate-500 animate-pulse">Диалогов больше нет...</p>
        {/if}
    </div>

    <!-- Все твои модалки остаются здесь без изменений -->
    <AddCategoryModal bind:isOpen={isModalOpen} on:add={handleAddCategory} />
    <ChatContextMenu bind:isOpen={isContextMenuOpen} chatTitle={contextMenuChatTitle} actions={contextMenuActions} />
    <ChatsFoldersModal bind:isOpen={isFoldersModalOpen} chatId={folderModalChatId} chatTitle={folderModalChatTitle} />
    <ChatContextMenu bind:isOpen={isGroupContextMenuOpen} chatTitle={groupContextMenuTitle} actions={groupContextMenuActions} />
    <RenameModal
            bind:isOpen={isRenameModalOpen}
            itemId={renameItemId}
            currentTitle={renameCurrentTitle}
            modalTitle={renameModalTitle}
            eventType={renameEventType}
            eventCode={renameEventCode}
            itemKey={renameEventKey}
            extraParams={renameExtraParams}
    />
    <ConfirmModal
            bind:isOpen={isDeleteModalOpen}
            title={deleteModalTitle}
            message={deleteModalMessage}
            confirmText={deleteModalConfirmText}
            isDanger={true}
            on:confirm={() => {
                if (pendingDeleteAction) {
                    pendingDeleteAction();
                    pendingDeleteAction = null;
                }
            }}
    />
</div>

<HintToast
        id="hint_hello_new_user_footer_v1"
        title="Добро пожаловать!"
        text="В меню вы можете выбрать вариант общения с AI моделью. Это может быть чат ассистент или генератор изображений"
        accentColor="indigo"
        position="bottom"
>
    <Zap slot="icon" class="w-5 h-5 text-emerald-400" />
</HintToast>

<HintToast
        id="hint_hello_new_user_top_v1"
        after="hint_hello_new_user_footer_v1"
        title="Создавайте группы!"
        text="Группируйте чаты в папки по смыслу, если это необходимо."
        accentColor="indigo"
        position="top"
>
    <Folders slot="icon" class="w-5 h-5 text-purple-400" />
</HintToast>

<style>
    .shadow-inner {
        box-shadow: inset 0 2px 4px rgba(255,255,255,0.2), 0 4px 10px rgba(0,0,0,0.3);
    }
    .scrollbar-none::-webkit-scrollbar {
        display: none;
    }
    .scrollbar-none {
        -ms-overflow-style: none;
        scrollbar-width: none;
    }
     button {
         transition: all 0.2s cubic-bezier(0.4, 0, 0.2, 1);
     }
</style>