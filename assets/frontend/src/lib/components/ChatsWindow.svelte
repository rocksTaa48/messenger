<script lang="ts">
    import
    {
        Folder,
        FolderX,
        Trash2,
        Pencil,
        Pin,
        PinOff,
        Zap,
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
    import AssistantWelcome from './partials/AssistantWelcome.svelte';
    import { dict } from '../i18n/dict';
    import { lang } from '../../stores/multilanguage';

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

    let isModalOpen = false;
    let isFoldersModalOpen = false;
    let folderModalChatId: string | null = null;
    let folderModalChatTitle = '';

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

        contextMenuChatTitle = chat.name || chat.title || dict[$lang].noname;

        const isOnSpecificFolder = activeCategoryId && activeCategoryId !== null;


        contextMenuActions = [
            {
                id: 'folder',
                label: isOnSpecificFolder ? dict[$lang].remove_from_folder : dict[$lang].move_to_dir,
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
                        folderModalChatTitle = chat.name || chat.title || dict[$lang].noname;
                        isContextMenuOpen = false;
                        isFoldersModalOpen = true;
                    }
                }
            },
            {
                id: 'pin',
                label: chat.is_pinned ? dict[$lang].unpin : dict[$lang].pin,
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
                label: dict[$lang].rename,
                icon: Pencil,
                onClick: () => {
                    console.log('Rename chat:', chat.id);
                    isGroupContextMenuOpen = false;

                    // Настраиваем и открываем модалку переименования
                    renameItemId = chat.id.toString();
                    renameCurrentTitle = chat.title;
                    renameEventKey = "chat_id";
                    renameModalTitle = dict[$lang].rename_chat;
                    renameEventType = 'chat:click_update_chat';
                    renameEventCode = "update_title";
                    renameExtraParams = { group_id: activeCategoryId || null };
                    isRenameModalOpen = true;
                }
            },
            {
                id: 'delete',
                label: dict[$lang].delete_chat,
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
                    deleteModalTitle = dict[$lang].delete_chat + '?';
                    deleteModalMessage = dict[$lang].you_are_confirm_delete_chat;
                    deleteModalConfirmText = dict[$lang].delete;
                    isDeleteModalOpen = true;
                }
            }
        ];

        isContextMenuOpen = true;
    }

    function handleWelcomeSelect(e: CustomEvent<'chat' | 'image'>) {
        const type = e.detail;
        if (type === 'chat') {
            appState.goTo({ screen: 'new_chat', params: {} });
        } else if (type === 'image') {
            appState.goTo({ screen: 'new_chat', params: { is_image_session: true } });
        }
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

        groupContextMenuTitle = group.title || dict[$lang].folder;

        groupContextMenuActions = [
            {
                id: 'rename',
                label: dict[$lang].rename,
                icon: Pencil,
                onClick: () => {
                    isGroupContextMenuOpen = false;

                    // Настраиваем и открываем модалку переименования
                    renameItemId = group.id;
                    renameCurrentTitle = group.title;
                    renameEventKey = "group_id";
                    renameModalTitle = dict[$lang].rename_folder;
                    renameEventType = 'chat:click_update_group';
                    renameEventCode = "update_title";
                    isRenameModalOpen = true;
                }
            },
            {
                id: 'delete',
                label: dict[$lang].delete_folder,
                icon: Trash2,
                isDanger: true,

                onClick: () => {
                    isContextMenuOpen = false;
                    pendingDeleteAction = () => {
                        appState.send("chat:click_remove_group", { group_id: group.id, action: "remove" });
                    };
                    deleteModalTitle = dict[$lang].delete_folder +'?';
                    deleteModalMessage = dict[$lang].you_are_confirm_delete_folder;
                    deleteModalConfirmText = dict[$lang].delete;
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
    let renameModalTitle = dict[$lang].rename_folder;
    let renameEventType: string;
    let renameEventCode: string;
    let renameEventKey: string;
    let renameExtraParams: Record<string, any> = {};

    // Подтверждение модалка
    let isDeleteModalOpen = false;
    let deleteModalTitle = "";
    let deleteModalMessage = "";
    let deleteModalConfirmText = dict[$lang].delete;
    let pendingDeleteAction: (() => void) | null = null;

</script>

<div class="flex flex-col h-full w-full bg-tg-bg rounded-[48px] px-1 text-tg-text font-sans border border-tg-hint/15 shadow-2xl overflow-hidden">

    <!-- ЗАГОЛОВОК ОКНА -->
    <div class="px-2 pt-2 select-none">
        <!-- ВЕРХНЯЯ ПАНЕЛЬ: ЗАГОЛОВОК -->
        <div class="flex items-center justify-between h-10">
            <button
                    on:click={() => isModalOpen = true}
                    class="w-10 h-10 text-tg-link transition-colors border-b-2 border-transparent
                     pb-1 transition-transform active:scale-95"
            >
                <FolderPlus size={22} />
            </button>

            <p class="text-[26px] font-semibold tracking-tight text-tg-text">
                {dict[$lang].chats}
            </p>

            <div class="w-10"></div>
        </div>
    </div>

    <!-- ПРОКРУЧИВАЕМЫЙ КОНТЕЙНЕР С ЧАТАМИ -->
    <div class="flex-1 overflow-y-auto pb-24 scrollbar-none space-y-2 px-2 w-full relative">

        <!-- ЛЕНТА ПАПОК -->
        <div class="sticky top-0 z-10 -mx-2 px-1 py-1 mb-2">
            <div class="rounded-[32px] overflow-hidden border border-tg-hint/15 bg-tg-card backdrop-blur-2xl">
                <div class="flex items-center gap-2 overflow-x-auto whitespace-nowrap scrollbar-none px-3 py-2 touch-pan-x">
                    <!-- КНОПКА ALL -->
                    <button class="h-8 px-4 rounded-full text-[13px] font-medium transition-all duration-200 flex
                             items-center justify-center select-none active:scale-95 shrink-0
                        {activeCategoryId === null
                            ? 'bg-tg-secondary-bg/5 text-tg-link backdrop-blur-2xl'
                            : 'text-tg-hint hover:text-tg-text hover:bg-tg-card'}"
                            on:click={() => appState.goTo({ screen: 'chats' })}
                    >
                        {dict[$lang].all}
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
                                    ? 'bg-tg-card text-tg-link backdrop-blur-2xl'
                                    : 'text-tg-hint hover:text-tg-text hover:bg-tg-card/60'}"
                            >
                                {group.title}
                            </button>
                        {/each}
                    {/if}
                </div>
            </div>
        </div>

        <!-- СПИСОК ЧАТОВ -->
        {#if $appState && $appState.chats_list && $appState.chats_list.length > 0}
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
                        <div class="w-full text-center py-4 text-xs text-tg-hint animate-pulse">
                            Подгружаем старые чаты...
                        </div>
                    {:else}
                        <div class="w-full text-center py-4 text-[10px] text-tg-hint/80">
                            ⬇️ Прокрутите для загрузки
                        </div>
                    {/if}
                </div>
            {:else if $appState.chats_list.length > 0}
                <div class="w-full text-center py-4 text-[10px] text-tg-hint/80">
                    📦 Все чаты загружены
                </div>
            {/if}
        {:else}
            <div class="absolute inset-0 z-0">
                <AssistantWelcome on:select={handleWelcomeSelect} />
            </div>
        {/if}
    </div>

    <!-- Модалки -->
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
    <Zap slot="icon" class="w-5 h-5 text-tg-link/60" />
</HintToast>

<HintToast
        id="hint_hello_new_user_top_v1"
        after="hint_hello_new_user_footer_v1"
        title="Создавайте группы!"
        text="Группируйте чаты в папки по смыслу, если это необходимо."
        accentColor="indigo"
        position="top"
>
    <Folders slot="icon" class="w-5 h-5 text-tg-link/60" />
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