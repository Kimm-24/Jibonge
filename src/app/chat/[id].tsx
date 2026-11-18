// src/app/chat/[id].tsx
import Avatar from "@/components/avatar";
import Button from "@/components/button";
import MessageBubble from "@/components/message_bubble";
import { sameMinute } from "@/lib/format_time";
import { supabase } from "@/lib/supabase";
import { Ionicons } from "@expo/vector-icons";
import { useLocalSearchParams, useRouter } from "expo-router";
import { useCallback, useEffect, useRef, useState } from "react";
import {
  ActivityIndicator,
  AppState,
  FlatList,
  Keyboard,
  KeyboardAvoidingView,
  Platform,
  Pressable,
  Text,
  TextInput,
  View,
} from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

type Msg = {
  id: string;
  sender_id: string;
  body: string;
  created_at: string;
  read_at: string | null;
  pending?: boolean; // local only: shown while the insert is in flight
};

type Person = {
  id: string;
  username: string;
  display_name: string | null;
};

const PAGE_SIZE = 50; // Week 3 adds "load older" on top of this
const MESSAGE_COLUMNS = "id, sender_id, body, created_at, read_at";

// Client-generated id so a failed send can be retried safely in Week 3
const makeId = () =>
  "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0;
    return (c === "x" ? r : (r & 0x3) | 0x8).toString(16);
  });

const formatTime = (iso: string) =>
  new Date(iso).toLocaleTimeString([], {
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  });

// Newest first, matching the load query (created_at desc, then id desc)
const byNewest = (a: Msg, b: Msg) => {
  const diff = Date.parse(b.created_at) - Date.parse(a.created_at);
  if (diff !== 0) return diff;
  return a.id < b.id ? 1 : a.id > b.id ? -1 : 0;
};

// Combine what's on screen with rows from the server, de-duplicated by id.
// Server rows win (fresh read_at, real timestamp). Local-only messages are kept:
// pending sends, and anything that arrived over Realtime during a fetch.
const mergeMessages = (local: Msg[], server: Msg[]) => {
  const serverIds = new Set(server.map((m) => m.id));
  const extras = local.filter((m) => !serverIds.has(m.id));
  return [...server, ...extras].sort(byNewest);
};

const ChatScreen = () => {
  const params = useLocalSearchParams<{ id: string }>();
  const conversationId = Array.isArray(params.id) ? params.id[0] : params.id;

  const router = useRouter();
  const insets = useSafeAreaInsets();
  const listRef = useRef<FlatList<Msg>>(null);

  // Refs so Realtime and AppState callbacks always see the current values
  const myIdRef = useRef<string | null>(null);
  const readyRef = useRef(false); // true only while the chat itself is on screen

  const [myId, setMyId] = useState<string | null>(null);
  const [other, setOther] = useState<Person | null>(null);
  // Newest first: the list is rendered inverted, so index 0 is the bottom of the screen
  const [messages, setMessages] = useState<Msg[]>([]);

  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");

  const [text, setText] = useState("");
  const [sendError, setSendError] = useState("");
  const [inputFocused, setInputFocused] = useState(false);
  const [keyboardVisible, setKeyboardVisible] = useState(false);

  // Mark the other person's messages as read. Only while the app is in the
  // foreground and the chat is actually showing. The server only ever touches
  // messages we didn't send, and returns 0 when there is nothing to do.
  const markRead = useCallback(async () => {
    if (!conversationId) return;
    if (!readyRef.current) return;
    if (AppState.currentState !== "active") return;

    try {
      const { error: readError } = await supabase.rpc(
        "mark_conversation_read",
        { p_conversation_id: conversationId },
      );
      if (readError && __DEV__) {
        console.log("mark read failed:", readError.message);
      }
    } catch (e) {
      if (__DEV__) console.log("mark read threw:", String(e));
    }
  }, [conversationId]);

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    readyRef.current = false;

    try {
      const { data: sessionData } = await supabase.auth.getSession();
      const uid = sessionData.session?.user.id;
      if (!uid || !conversationId) {
        setError("Couldn't open this chat.");
        return;
      }
      myIdRef.current = uid;
      setMyId(uid);

      // RLS only returns conversations you belong to
      const { data: convo, error: convoError } = await supabase
        .from("conversations")
        .select("user_a, user_b")
        .eq("id", conversationId)
        .maybeSingle();

      if (convoError) {
        setError(
          "Couldn't load this chat. Check your connection and try again.",
        );
        return;
      }
      if (!convo) {
        setError("This chat doesn't exist or you don't have access to it.");
        return;
      }

      const otherId = convo.user_a === uid ? convo.user_b : convo.user_a;

      const [profileRes, messagesRes] = await Promise.all([
        supabase
          .from("profiles")
          .select("id, username, display_name")
          .eq("id", otherId)
          .maybeSingle(),
        supabase
          .from("messages")
          .select(MESSAGE_COLUMNS)
          .eq("conversation_id", conversationId)
          .order("created_at", { ascending: false })
          .order("id", { ascending: false })
          .limit(PAGE_SIZE),
      ]);

      if (profileRes.error || !profileRes.data || messagesRes.error) {
        setError(
          "Couldn't load this chat. Check your connection and try again.",
        );
        return;
      }

      setOther(profileRes.data as Person);
      // Merge, don't overwrite: a message may have arrived over Realtime meanwhile
      setMessages((prev) =>
        mergeMessages(prev, (messagesRes.data ?? []) as Msg[]),
      );

      // The chat is on screen now: clear its unread badge
      readyRef.current = true;
      markRead();
    } catch {
      setError("Network error. Check your connection and try again.");
    } finally {
      setLoading(false);
    }
  }, [conversationId, markRead]);

  useEffect(() => {
    load();
  }, [load]);

  // Quiet catch-up: fetch the newest page and merge it in. No spinner, and
  // failures are only logged because the next trigger will try again.
  const syncLatest = useCallback(
    async (reason: string) => {
      if (!conversationId) return;

      try {
        const { data, error: syncError } = await supabase
          .from("messages")
          .select(MESSAGE_COLUMNS)
          .eq("conversation_id", conversationId)
          .order("created_at", { ascending: false })
          .order("id", { ascending: false })
          .limit(PAGE_SIZE);

        if (syncError || !data) {
          if (__DEV__)
            console.log("chat sync failed:", reason, syncError?.message);
          return;
        }
        const rows = data as Msg[];
        setMessages((prev) => mergeMessages(prev, rows));

        // Caught up on something the other person sent: mark it read
        const me = myIdRef.current;
        if (rows.some((m) => m.sender_id !== me && m.read_at === null)) {
          markRead();
        }
      } catch (e) {
        if (__DEV__) console.log("chat sync threw:", reason, String(e));
      }
    },
    [conversationId, markRead],
  );

  // Realtime: new messages in this conversation (RLS still applies).
  // Realtime doesn't replay what we missed, so every (re)connect triggers a sync.
  useEffect(() => {
    if (!conversationId) return;

    const channel = supabase
      .channel(`chat:${conversationId}`)
      .on(
        "postgres_changes",
        {
          event: "INSERT",
          schema: "public",
          table: "messages",
          filter: `conversation_id=eq.${conversationId}`,
        },
        (payload) => {
          const row = payload.new as Msg;
          const incoming: Msg = {
            id: row.id,
            sender_id: row.sender_id,
            body: row.body,
            created_at: row.created_at,
            read_at: row.read_at,
          };
          setMessages((prev) => mergeMessages(prev, [incoming]));

          // Someone else's message arrived while we're looking at the chat
          if (incoming.sender_id !== myIdRef.current) markRead();
        },
      )
      .subscribe((status) => {
        if (__DEV__) console.log("chat realtime:", status);
        if (status === "SUBSCRIBED") syncLatest("subscribed");
      });

    return () => {
      supabase.removeChannel(channel);
    };
  }, [conversationId, syncLatest, markRead]);

  // Returning to the foreground (or the browser tab becoming visible)
  useEffect(() => {
    const sub = AppState.addEventListener("change", (state) => {
      if (state === "active") syncLatest("foreground");
    });
    return () => sub.remove();
  }, [syncLatest]);

  // Track the keyboard so the composer doesn't double-count the bottom safe area
  useEffect(() => {
    const showEvent =
      Platform.OS === "ios" ? "keyboardWillShow" : "keyboardDidShow";
    const hideEvent =
      Platform.OS === "ios" ? "keyboardWillHide" : "keyboardDidHide";
    const show = Keyboard.addListener(showEvent, () =>
      setKeyboardVisible(true),
    );
    const hide = Keyboard.addListener(hideEvent, () =>
      setKeyboardVisible(false),
    );
    return () => {
      show.remove();
      hide.remove();
    };
  }, []);

  const handleSend = async () => {
    const body = text.trim();
    if (!body || !myId || !conversationId) return;

    const messageId = makeId();
    const optimistic: Msg = {
      id: messageId,
      sender_id: myId,
      body,
      created_at: new Date().toISOString(),
      read_at: null,
      pending: true,
    };

    // Show it immediately, clear the input
    setText("");
    setSendError("");
    setMessages((prev) => [optimistic, ...prev]);
    listRef.current?.scrollToOffset({ offset: 0, animated: true });

    try {
      const { data, error: insertError } = await supabase
        .from("messages")
        .insert({
          id: messageId,
          conversation_id: conversationId,
          sender_id: myId,
          body,
        })
        .select(MESSAGE_COLUMNS)
        .single();

      if (insertError || !data)
        throw insertError ?? new Error("No data returned");

      // Swap the optimistic copy for the saved row (real timestamp, same id)
      setMessages((prev) =>
        prev.map((m) => (m.id === messageId ? (data as Msg) : m)),
      );
    } catch {
      // Simple handling for today; Week 3 adds a proper "failed, tap to retry" bubble
      setMessages((prev) => prev.filter((m) => m.id !== messageId));
      setText((current) => current || body);
      setSendError(
        "Couldn't send your message. Check your connection and try again.",
      );
    }
  };

  const canSend = text.trim().length > 0;
  const otherName = other?.display_name?.trim() || other?.username || "";

  // ---------- Loading and error states ----------
  if (loading) {
    return (
      <View
        className="flex-1 items-center justify-center bg-background"
        style={{ paddingTop: insets.top }}
      >
        <ActivityIndicator color="#d2432e" />
      </View>
    );
  }

  if (error || !other || !myId) {
    return (
      <View
        className="flex-1 items-center justify-center bg-background px-6"
        style={{ paddingTop: insets.top }}
      >
        <Text className="mb-6 text-center font-nunito-regular text-body text-ink">
          {error || "Something went wrong."}
        </Text>
        <Button title="Try again" onPress={load} />
        <Pressable
          onPress={() => router.back()}
          accessibilityRole="button"
          className="mt-4 items-center py-3.5"
        >
          <Text className="font-nunito-bold text-label text-primary">
            Go back
          </Text>
        </Pressable>
      </View>
    );
  }

  // ---------- Chat ----------
  return (
    <View className="flex-1 bg-background" style={{ paddingTop: insets.top }}>
      {/* Header */}
      <View className="flex-row items-center gap-3 border-b border-line px-3 pb-3 pt-2">
        <Pressable
          onPress={() => router.back()}
          accessibilityRole="button"
          accessibilityLabel="Go back"
          hitSlop={8}
          className="p-1"
        >
          <Ionicons name="chevron-back" size={26} color="#3b2a25" />
        </Pressable>
        <Avatar name={otherName} seed={other.id} size={40} />
        <View className="flex-1">
          <Text
            className="font-nunito-bold text-label text-ink"
            numberOfLines={1}
          >
            {otherName}
          </Text>
          <Text
            className="font-nunito-regular text-caption text-ink-muted"
            numberOfLines={1}
          >
            @{other.username}
          </Text>
        </View>
      </View>

      <KeyboardAvoidingView behavior="padding" className="flex-1">
        {/* Messages */}
        {messages.length === 0 ? (
          <View className="flex-1 items-center justify-center px-8">
            <Text className="font-nunito-bold text-heading text-ink">
              Say hi 👋
            </Text>
            <Text className="mt-1 text-center font-nunito-regular text-body text-ink-muted">
              Send the first message to {otherName}.
            </Text>
          </View>
        ) : (
          <FlatList
            ref={listRef}
            data={messages}
            inverted
            keyExtractor={(item) => item.id}
            keyboardShouldPersistTaps="handled"
            keyboardDismissMode="on-drag"
            contentContainerStyle={{ paddingVertical: 12 }}
            renderItem={({ item, index }) => {
              const newer = messages[index - 1]; // shown below this one
              const older = messages[index + 1]; // shown above this one
              return (
                <MessageBubble
                  body={item.body}
                  mine={item.sender_id === myId}
                  time={formatTime(item.created_at)}
                  pending={item.pending}
                  firstInRun={
                    !older ||
                    older.sender_id !== item.sender_id ||
                    !sameMinute(older.created_at, item.created_at)
                  }
                  lastInRun={
                    !newer ||
                    newer.sender_id !== item.sender_id ||
                    !sameMinute(newer.created_at, item.created_at)
                  }
                />
              );
            }}
          />
        )}

        {/* Send error */}
        {sendError ? (
          <Text className="px-5 pb-2 font-nunito-regular text-caption text-error">
            {sendError}
          </Text>
        ) : null}

        {/* Composer */}
        <View
          className="px-4 pt-2"
          style={{ paddingBottom: keyboardVisible ? 8 : insets.bottom + 8 }}
        >
          <View
            className={`flex-row items-end rounded-[24px] border bg-surface py-1.5 pl-4 pr-1.5 ${
              inputFocused ? "border-ink" : "border-line"
            }`}
          >
            <TextInput
              value={text}
              onChangeText={(value) => {
                setText(value);
                if (sendError) setSendError("");
              }}
              onFocus={() => setInputFocused(true)}
              onBlur={() => setInputFocused(false)}
              placeholder="Message"
              placeholderTextColor="#836863"
              multiline
              maxLength={4000}
              textAlignVertical="center"
              className="max-h-[120px] flex-1 py-2 font-nunito-regular text-body text-ink"
            />
            <Pressable
              onPress={handleSend}
              disabled={!canSend}
              accessibilityRole="button"
              accessibilityLabel="Send message"
              className={`h-10 w-10 items-center justify-center rounded-full bg-primary active:opacity-80 ${
                canSend ? "" : "opacity-40"
              }`}
            >
              <Ionicons name="arrow-up" size={22} color="#ffffff" />
            </Pressable>
          </View>
        </View>
      </KeyboardAvoidingView>
    </View>
  );
};

export default ChatScreen;
