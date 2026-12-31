<script lang="ts">
  import { onMount } from 'svelte';
  import { appState } from './stores/socketStore';
  import { initTMA } from './lib/tma/init';

  // COMPONENTS----->
  import Footer from './lib/components/Footer.svelte';
  import Chats from './lib/components/ChatsWindow.svelte';
  import Messenger from './lib/components/MessengerWindow.svelte';
  import Settings from './lib/components/SettingsWindow.svelte';
  import AlertToast from "./lib/components/partials/AlertToast.svelte";
  import NewSessionModal from './lib/components/partials/NewSessionModal.svelte';
  import {Globe} from "lucide-svelte";
  import loaderWebp from "../src/assets/loader.webp"

  let viewportHeight = 0;

  // =================================================================================
  // ------------------------- Алерты падения сети -----------------------------------
  // =================================================================================
  let isOfflineAlert = false;
  let isOnlineAlert = false;
  let isErrorAlert = false;
  let wasConnectedOnce = false;
  let wasDisconnected = false;

  $: if ($appState?.status === 'connected') {
    if (wasConnectedOnce && wasDisconnected) {
      isOnlineAlert = true;
    }
    isOfflineAlert = false;
    isErrorAlert = false;
    wasDisconnected = false;
    wasConnectedOnce = true;
  } else if ($appState?.status === 'connecting' && wasConnectedOnce) {
    isOnlineAlert = false;
    isErrorAlert = false;
    isOfflineAlert = true;
    wasDisconnected = true;
  } else if ($appState?.status === 'error' && wasConnectedOnce) {
    isOnlineAlert = false;
    isOfflineAlert = false;
    isErrorAlert = true;
    wasDisconnected = true;
  }

  $: socketIndicatorClass = $appState?.status === 'connected'
          ? 'bg-emerald-400 animate-ping'
          : $appState?.status === 'error'
                  ? 'bg-red-500'
                  : 'bg-amber-500';

  // Модалка новой сессии
  let isNewSessionModalOpen = false;

  onMount(() => {
    initTMA();
    const tgWebApp = (window as any).Telegram?.WebApp;
    const initData = tgWebApp?.initData || "test_init_data_for_dev";
    tgWebApp?.ready();
    appState.initSession(initData);

    const vv = window.visualViewport;

    const isEditableFocused = () => {
      const el = document.activeElement;
      return el instanceof HTMLTextAreaElement || el instanceof HTMLInputElement;
    };

    const updateHeight = () => {
      viewportHeight = isEditableFocused()
              ? (vv?.height ?? window.innerHeight)
              : window.innerHeight;
    };

    const onVV = () => updateHeight();
    const onFocus = () => updateHeight();
    const onResize = () => updateHeight();

    vv?.addEventListener('resize', onVV);
    vv?.addEventListener('scroll', onVV);
    window.addEventListener('focusin', onFocus);
    window.addEventListener('focusout', onFocus);
    window.addEventListener('resize', onResize);

    updateHeight();

    return () => {
      vv?.removeEventListener('resize', onVV);
      vv?.removeEventListener('scroll', onVV);
      window.removeEventListener('focusin', onFocus);
      window.removeEventListener('focusout', onFocus);
      window.removeEventListener('resize', onResize);
    };
  });

  // По умолчанию — экран чатов (меню удалено)
  $: currentScreen = $appState.nav_context?.screen || 'chats';

  // Футер: Chats и Settings
  function handleTabChange(e: CustomEvent<string>) {
    const targetTab = e.detail;
    if (targetTab === 'Chats') appState.goTo({ screen: 'chats', params: {} });
    if (targetTab === 'Settings') appState.goTo({ screen: 'settings' });
  }

  // Открыть модалку выбора типа сессии
  function handleOpenNewSession() {
    isNewSessionModalOpen = true;
  }

  // Обработать выбор типа сессии из модалки
  function handleNewSessionSelect(e: CustomEvent<'chat' | 'image'>) {
    const type = e.detail;
    if (type === 'chat') {
      appState.goTo({ screen: 'new_chat', params: {} });
    } else if (type === 'image') {
      appState.goTo({ screen: 'new_chat', params: { is_image_session: true } });
    }
  }

  $: activeTabLabel =
          currentScreen === 'chats' ? 'Chats' :
                  currentScreen === 'settings' ? 'Settings' :
                          'Chats';

</script>

<main
        class="fixed top-0 left-0 right-0 flex flex-col bg-tg-bg text-tg-text overflow-hidden justify-center items-center"
        style="height: {viewportHeight > 0 ? viewportHeight + 'px' : '100dvh'};"
>

  <!-- Лоадер -->
  {#if !wasConnectedOnce && (!$appState || $appState.status === 'connecting')}
    <div class="flex flex-col items-center">
      <img
              src={loaderWebp}
              alt="Loading..."
              class="w-48 h-48 object-contain translate-y-[64px] relative z-20 pointer-events-none"
      />
      <p class="text-slate-400 animate-pulse relative z-10">
        Connecting... Проверяем сеть...
      </p>
    </div>

    <!-- Ошибка авторизации -->
  {:else if !wasConnectedOnce && $appState?.status === 'error'}
    <div class="text-red-400 bg-red-950/50 border border-red-900 p-4 rounded-xl text-center">
      <h2 class="font-bold text-lg mb-1">Ошибка авторизации</h2>
      <p class="text-sm opacity-90">Отклонен сервером.</p>
    </div>

    <!-- Основной UI -->
  {:else}
    <div class="w-full flex-1 flex flex-col min-h-0 px-1 pt-1 pb-1">

      <span class="w-2 h-2 rounded-full absolute top-2 right-2 {socketIndicatorClass}"></span>

      <!-- Список чатов (с empty state внутри) -->
      {#if currentScreen === 'chats'}
        <Chats on:newSession={handleOpenNewSession} />
      {/if}

      <!-- Внутри конкретного диалога -->
      {#if currentScreen === 'inside_chat'}
        <Messenger on:back={() => appState.goBack()} />
      {/if}

      <!-- Новый чат -->
      {#if currentScreen === 'new_chat'}
        <Messenger on:back={() => appState.goBack()} />
      {/if}

      <!-- Настройки -->
      {#if currentScreen === 'settings'}
        <Settings on:back={() => appState.goBack()} />
      {/if}

    </div>

    <!-- Футер: скрываем внутри чата и внутри нового чата -->
    {#if currentScreen !== 'inside_chat' && currentScreen !== 'new_chat'}
      <Footer
              activeTab={activeTabLabel}
              on:change={handleTabChange}
              on:openNewSession={handleOpenNewSession}
      />
    {/if}
  {/if}

  <!-- Модалка выбора типа сессии -->
  <NewSessionModal
          bind:isOpen={isNewSessionModalOpen}
          on:select={handleNewSessionSelect}
  />

  <!-- Алерты -->
  <AlertToast
          bind:show={isOfflineAlert}
          title="Warning!"
          ttl={3000}
          text="Connection is lost! Reconnecting to server..."
          accentColor="amber"
  >
    <Globe slot="icon" class="w-5 h-5 text-amber-400" />
  </AlertToast>

  <AlertToast
          bind:show={isOnlineAlert}
          ttl={3000}
          title="Notify"
          text="Connection success! You are back online."
          accentColor="emerald"
  >
    <Globe slot="icon" class="w-5 h-5 text-emerald-400" />
  </AlertToast>

  <AlertToast
          bind:show={isErrorAlert}
          ttl={99999}
          title="Error"
          text="Server connection error. Trying to reconnect..."
          accentColor="red"
  >
    <Globe slot="icon" class="w-5 h-5 text-red-400" />
  </AlertToast>
</main>