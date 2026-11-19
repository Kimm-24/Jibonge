// src/app/(tabs)/index.tsx
import Button from "@/components/button";
import InboxRow, { type InboxItem } from "@/components/inbox_row";
import { supabase } from "@/lib/supabase";
import { Ionicons } from "@expo/vector-icons";
import { useFocusEffect, useRouter } from "expo-router";
import { useCallback, useRef, useState } from "react";
import {
  ActivityIndicator,
  AppState,
  FlatList,
  Pressable,
  RefreshControl,
  Text,
  View,
} from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

const REFETCH_DELAY_MS = 300; // collapses a burst of events into one refetch

const Inbox = () => {
  const router = useRouter();
  const insets = useSafeAreaInsets();
  const refetchTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const [items, setItems] = useState<InboxItem[]>([]);
  const [loading, setLoading] = useState(true); // first load only
  const [refreshing, setRefreshing] = useState(false);
  const [error, setError] = useState("");

  // Sets items or error. Rows already on screen are kept on failure.
  const fetchInbox = useCallback(async () => {
    try {
      const { data, error: rpcError } = await supabase.rpc("get_inbox");
      if (rpcError) {
        setError("Couldn't load your chats. Check your connection.");
        return;
      }
      setItems((data ?? []) as InboxItem[]);
      setError("");
    } catch {
      setError("Network error. Check your connection.");
    }
  }, []);

  // Many events can arrive together; refetch once, shortly after the last one
  const scheduleRefetch = useCallback(() => {
    if (refetchTimer.current) clearTimeout(refetchTimer.current);
    refetchTimer.current = setTimeout(() => {
      fetchInbox();
    }, REFETCH_DELAY_MS);
  }, [fetchInbox]);

  // While the Inbox is focused: load, listen for message changes, and catch up
  // when the app returns to the foreground. Everything is undone on blur, so
  // nothing runs underneath an open chat.
  useFocusEffect(
    useCallback(() => {
      fetchInbox().finally(() => setLoading(false));

      const channel = supabase
        .channel("inbox")
        .on(
          "postgres_changes",
          { event: "*", schema: "public", table: "messages" },
          () => scheduleRefetch(),
        )
        .subscribe((status) => {
          if (__DEV__) console.log("inbox realtime:", status);
          // Realtime doesn't replay missed events, so catch up on every connect
          if (status === "SUBSCRIBED") scheduleRefetch();
        });

      const appSub = AppState.addEventListener("change", (state) => {
        if (state === "active") scheduleRefetch();
      });

      return () => {
        if (refetchTimer.current) clearTimeout(refetchTimer.current);
        supabase.removeChannel(channel);
        appSub.remove();
      };
    }, [fetchInbox, scheduleRefetch]),
  );

  const onRefresh = async () => {
    setRefreshing(true);
    await fetchInbox();
    setRefreshing(false);
  };

  const retry = async () => {
    setLoading(true);
    await fetchInbox();
    setLoading(false);
  };

  const openChat = (id: string) =>
    router.push({ pathname: "/chat/[id]", params: { id } });

  return (
    <View
      className="flex-1 bg-background px-5"
      style={{ paddingTop: insets.top }}
    >
      <View className="flex-row items-center justify-between pb-4 pt-3">
        <Text className="font-nunito-bold text-title text-ink">Chats</Text>
        <Pressable
          onPress={() => router.push("/new_chat")}
          accessibilityRole="button"
          accessibilityLabel="New chat"
          className="h-11 w-11 items-center justify-center rounded-full bg-primary active:opacity-80"
        >
          <Ionicons name="add" size={26} color="#ffffff" />
        </Pressable>
      </View>

      {loading ? (
        <View className="flex-1 items-center justify-center pb-16">
          <ActivityIndicator color="#d2432e" />
        </View>
      ) : error && items.length === 0 ? (
        <View className="flex-1 items-center justify-center px-4 pb-16">
          <Text className="mb-6 text-center font-nunito-regular text-body text-ink">
            {error}
          </Text>
          <Button title="Try again" onPress={retry} />
        </View>
      ) : (
        <>
          {error ? (
            <Text className="pb-2 font-nunito-regular text-caption text-error">
              {error}
            </Text>
          ) : null}

          <View className="mb-3 flex-1 overflow-hidden rounded-card bg-surface">
            <FlatList
              data={items}
              keyExtractor={(item) => item.conversation_id}
              renderItem={({ item }) => (
                <InboxRow
                  item={item}
                  onPress={() => openChat(item.conversation_id)}
                />
              )}
              ItemSeparatorComponent={() => (
                <View className="ml-[76px] h-px bg-line" />
              )}
              refreshControl={
                <RefreshControl
                  refreshing={refreshing}
                  onRefresh={onRefresh}
                  tintColor="#d2432e"
                  colors={["#d2432e"]}
                />
              }
              contentContainerStyle={
                items.length === 0 ? { flexGrow: 1 } : undefined
              }
              ListEmptyComponent={
                <View className="flex-1 items-center justify-center px-6 py-16">
                  <Text className="font-nunito-bold text-heading text-ink">
                    No chats yet
                  </Text>
                  <Text className="mt-1 text-center font-nunito-regular text-body text-ink-muted">
                    Tap + to start one.
                  </Text>
                </View>
              }
            />
          </View>
        </>
      )}
    </View>
  );
};

export default Inbox;
