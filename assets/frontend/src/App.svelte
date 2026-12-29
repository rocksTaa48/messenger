<script lang="ts">
  import { onMount } from 'svelte';
  // Импортируем наш единый подправленный монолит-стор
  import { appState } from './stores/socketStore';
  import { initTMA } from './lib/tma/init';

  // COMPONENTS----->
  import Menu from './lib/components/MenuScreen.svelte';
  import Footer from './lib/components/Footer.svelte';
  import Chats from './lib/components/ChatsWindow.svelte';
  import Messenger from './lib/components/MessengerWindow.svelte';
  import Settings from './lib/components/SettingsWindow.svelte';
  import AlertToast from "./lib/components/partials/AlertToast.svelte";
  import {Globe} from "lucide-svelte";
  import loaderWebp from "../src/assets/loader.webp"

  // Высота вьюпорта с учётом виртуальной клавиатуры.
  // 0 — означает "ещё не инициализировано", в этом случае используем 100dvh через CSS.
  let viewportHeight = 0;

  // =================================================================================
  // ------------------------- Алерты падения сети -----------------------------------
  // =================================================================================
  let isOfflineAlert = false;
  let isOnlineAlert = false;
  let isErrorAlert = false;    // ошибка сервера при реконнекте
  let wasConnectedOnce = false;
  let wasDisconnected = false; // переживает авто-скрытие offline-тоста, чтобы "back online" показывался даже на долгом реконнекте

  // Реактивно отслеживаем статус socketStore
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

  // Класс индикатора сокета
  $: socketIndicatorClass = $appState?.status === 'connected'
          ? 'bg-emerald-400 animate-ping'
          : $appState?.status === 'error'
                  ? 'bg-red-500'
                  : 'bg-amber-500';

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
              ? (vv?.height ?? window.innerHeight)   // клавиатура открыта: сжимаемся под неё
              : window.innerHeight;                   // клавиатура не нужна: полная высота
    };

    // Клавиатура открывается/закрывается: пересчитываем
    const onVV = () => updateHeight();
    // Фокус появился/ушёл: сразу пересчитываем, не дожидаясь vv.resize
    const onFocus = () => updateHeight();
    // На всякий случай: поворот экрана и т.п...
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

  // Логика скрытия футера: читаем состояние экрана прямо из локального nav_context
  $: currentScreen = $appState.nav_context?.screen || 'menu';

  // Перехват кликов из футера:  навигацией рулит клиент через goTo!
  function handleTabChange(e: CustomEvent<string>) {
    const targetTab = e.detail; // 'Chats', 'Agents', 'Settings'
    if (targetTab === 'Menu') appState.goTo({ screen: 'menu', params: {} });
    if (targetTab === 'Chats') appState.goTo({ screen: 'chats', params: {} });
    if (targetTab === 'CreateChat') appState.goTo({ screen: 'new_chat', params: {} });
    if (targetTab === 'CreateImageSession') appState.goTo({ screen: 'new_chat', params: {is_image_session: true} });
    if (targetTab === 'Settings') appState.goTo({ screen: 'settings' });
  }

  $: activeTabLabel =
          currentScreen == 'menu' ? 'Menu' :
                  currentScreen === 'chats' ? 'Chats' :
                          currentScreen === 'settings' ? 'Settings' :
                                  currentScreen === 'new_chat' ? 'CreateChat' :
                                          'Chats';

</script>

<!-- Основной контейнер с системным фоном -->
<main
        class="fixed top-0 left-0 right-0 flex flex-col bg-tg-bg text-tg-text overflow-hidden justify-center items-center"
        style="height: {viewportHeight > 0 ? viewportHeight + 'px' : '100dvh'};"
>

  <!-- Первый запуск и полноэкранный лоадер -->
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

    <!-- Первый запуск падает с ошибкой: выдаем полноэкранную ошибку авторизации -->
  {:else if !wasConnectedOnce && $appState?.status === 'error'}
    <div class="text-red-400 bg-red-950/50 border border-red-900 p-4 rounded-xl text-center">
      <h2 class="font-bold text-lg mb-1">Ошибка авторизации</h2>
      <p class="text-sm opacity-90">Отклонен сервером.</p>
    </div>

    <!-- Основной UI — показывается всё время, включая реконнект -->
  {:else}
    <div class="w-full flex-1 flex flex-col min-h-0 px-1 pt-1 pb-1">

      <!-- Индикатор живого real-time сокета: зелёный-пульс / янтарный / красный -->
      <span class="w-2 h-2 rounded-full absolute top-2 right-2 {socketIndicatorClass}"></span>

      <!-- Стартовое Меню -->
      {#if currentScreen === 'menu'}
        <Menu activeTab={activeTabLabel}
              on:change={handleTabChange}
        />
      {/if}

      <!-- Список чатов -->
      {#if currentScreen === 'chats'}
        <Chats />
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

    <!-- Футер. Передаем активную вкладку на основе локального стейта клиента -->
    {#if currentScreen !== 'inside_chat' && currentScreen !== 'new_chat'}
      <Footer
              activeTab={activeTabLabel}
              on:change={handleTabChange}
      />
    {/if}
  {/if}

  <!-- Алерт потери связи -->
  <AlertToast
          bind:show={isOfflineAlert}
          title="Warning!"
          ttl={3000}
          text="Connection is lost! Reconnecting to server..."
          accentColor="amber"
  >
    <Globe slot="icon" class="w-5 h-5 text-amber-400" />
  </AlertToast>

  <!-- Алерт успешного восстановления -->
  <AlertToast
          bind:show={isOnlineAlert}
          ttl={3000}
          title="Notify"
          text="Connection success! You are back online."
          accentColor="emerald"
  >
    <Globe slot="icon" class="w-5 h-5 text-emerald-400" />
  </AlertToast>

  <!-- Алерт ошибки сервера при реконнекте. -->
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