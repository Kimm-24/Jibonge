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
  status?: "sending" | "failed"; // local only: absent once the message is saved
};

type Person = {
  id: string;
  username: string;
  display_name: string | null;
};

const PAGE_SIZE = 50; // the newest page on open, and the size of each older page
const MESSAGE_COLUMNS = "id, sender_id, body, created_at, read_at";

// Client-generated id so a failed send can be retried safely: the same id is
// reused on retry, so the database can only ever hold the message once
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
// Server rows win (fresh read_at, real timestamp, no local status). Local-only
// messages are kept: sending or failed messages, and anything that arrived
// over Realtime during a fetch.
// One exception: read_at only ever goes from empty to set, never back. So if
// the screen already knows a message was read and a slightly older fetch says
// it wasn't, the screen is right and keeps its read_at.
const mergeMessages = (local: Msg[], server: Msg[]) => {
  const localById = new Map(local.map((m) => [m.id, m]));
  const merged = server.map((s): Msg => {
    const l = localById.get(s.id);
    return l && !s.read_at && l.read_at ? { ...s, read_at: l.read_at } : s;
  });
  const serverIds = new Set(server.map((m) => m.id));
  const extras = local.filter((m) => !serverIds.has(m.id));
  return [...merged, ...extras].sort(byNewest);
};

const ChatScreen = () => {
  const params = useLocalSearchParams<{ id: string }>();
  const conversationId = Array.isArray(params.id) ? params.id[0] : params.id;

  const router = useRouter();
  const insets = useSafeAreaInsets();
  const listRef = useRef<FlatList<Msg>>(null);

  // Back if there is somewhere to go back to. After a browser reload on this
  // URL there is no history, so go to the Inbox instead.
  const goBack = () => {
    if (router.canGoBack()) router.back();
    else router.replace("/");
  };

  // Refs so Realtime and AppState callbacks always see the current values
  const myIdRef = useRef<string | null>(null);
  const readyRef = useRef(false); // true only while the chat itself is on screen
  const inFlightRef = useRef<Set<string>>(new Set()); // ids being sent right now
  const loadingOlderRef = useRef(false); // true while an older page is being fetched

  const [myId, setMyId] = useState<string | null>(null);
  const [other, setOther] = useState<Person | null>(null);

  // Newest first: the list is rendered inverted, so index 0 is the bottom of the screen
  const [messages, setMessages] = useState<Msg[]>([]);

  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");

  // Older messages: more may exist, one is loading, or the last attempt failed
  const [hasMore, setHasMore] = useState(false);
  const [loadingOlder, setLoadingOlder] = useState(false);
  const [olderFailed, setOlderFailed] = useState(false);

  const [text, setText] = useState("");
  const [inputFocused, setInputFocused] = useState(false);
  const [keyboardVisible, setKeyboardVisible] = useState(false);

  // Dev log: how many messages are on screen
  useEffect(() => {
    if (__DEV__) console.log("chat messages on screen:", messages.length);
  }, [messages.length]);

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

      const firstPage = (messagesRes.data ?? []) as Msg[];

      setOther(profileRes.data as Person);

      // Merge, don't overwrite: a message may have arrived over Realtime meanwhile
      setMessages((prev) => mergeMessages(prev, firstPage));

      // A full page means there may be older messages behind it
      setHasMore(firstPage.length === PAGE_SIZE);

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
    // eslint-disable-next-line react-hooks/set-state-in-effect -- loading on mount; load() begins with setLoading(true) on purpose
    load();
  }, [load]);

  // Quiet catch-up: fetch the newest page and merge it in. No spinner, and
  // failures are only logged because the next trigger will try again. This is
  // also what repairs a "Seen" whose Realtime update was missed.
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
          if (__DEV__) {
            console.log("chat sync failed:", reason, syncError?.message);
          }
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

  // Realtime for this conversation (RLS still applies): new messages (INSERT)
  // and read receipts (UPDATE). Realtime doesn't replay what we missed, so every
  // (re)connect triggers a sync.
  useEffect(() => {
    if (!conversationId) return;

    // Unique name per subscription. supabase-js hands back an existing channel
    // for a repeated name, and removing one finishes asynchronously, so a fixed
    // name could give a new screen a channel that is already subscribed (which
    // throws). A unique name means two chat screens can never share a channel.
    const topic = `chat:${conversationId}:${Math.random().toString(36).slice(2, 8)}`;

    const channel = supabase
      .channel(topic)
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
      .on(
        "postgres_changes",
        {
          event: "UPDATE",
          schema: "public",
          table: "messages",
          filter: `conversation_id=eq.${conversationId}`,
        },
        (payload) => {
          const row = payload.new as Msg;
          if (__DEV__) console.log("chat read receipt:", row.id, row.read_at);

          // Only update a message that is already on screen. Never add one: an
          // older message the other person just read would otherwise land at the
          // top as a stray with a gap below it, and the pagination cursor would
          // jump over that gap. Older messages get their read_at when paged in.
          setMessages((prev) =>
            prev.map(
              (m): Msg =>
                m.id === row.id && m.read_at !== row.read_at
                  ? { ...m, read_at: row.read_at }
                  : m,
            ),
          );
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

  // ---------- Older messages ----------

  // Fetch the page just before the oldest SAVED message on screen. The cursor is
  // (created_at, id) so messages sharing one timestamp are never skipped, and the
  // timestamp stays the exact string the server sent (a JS Date would cut the
  // microseconds). Sending and failed bubbles carry the phone's clock and are never used.
  const loadOlder = async () => {
    if (!conversationId || !hasMore) return;
    if (loadingOlderRef.current) return; // one page at a time

    // messages is newest first, so the oldest saved message is the last one without a status
    let cursor: Msg | undefined;
    for (let i = messages.length - 1; i >= 0; i--) {
      if (!messages[i].status) {
        cursor = messages[i];
        break;
      }
    }
    if (!cursor) return;

    loadingOlderRef.current = true;
    setLoadingOlder(true);
    setOlderFailed(false);

    try {
      const { data, error: olderError } = await supabase
        .from("messages")
        .select(MESSAGE_COLUMNS)
        .eq("conversation_id", conversationId)
        .or(
          `created_at.lt.${cursor.created_at},and(created_at.eq.${cursor.created_at},id.lt.${cursor.id})`,
        )
        .order("created_at", { ascending: false })
        .order("id", { ascending: false })
        .limit(PAGE_SIZE);

      if (olderError || !data) {
        if (__DEV__)
          console.log("chat older page failed:", olderError?.message);
        setOlderFailed(true);
        return;
      }

      const rows = data as Msg[];
      if (__DEV__) {
        console.log(
          "chat older page:",
          rows.length,
          "rows, more:",
          rows.length === PAGE_SIZE,
        );
      }

      setMessages((prev) => mergeMessages(prev, rows));
      setHasMore(rows.length === PAGE_SIZE);
    } catch (e) {
      if (__DEV__) console.log("chat older page threw:", String(e));
      setOlderFailed(true);
    } finally {
      loadingOlderRef.current = false;
      setLoadingOlder(false);
    }
  };

  // ---------- Sending ----------

  // Mark a message failed, but only if it is still waiting on its send. If the
  // saved row already arrived (Realtime or sync), it has no status and is left alone.
  const markFailed = (messageId: string) =>
    setMessages((prev) =>
      prev.map(
        (m): Msg =>
          m.id === messageId && m.status === "sending"
            ? { ...m, status: "failed" }
            : m,
      ),
    );

  // Swap a local copy for the saved row. Skipped if the saved row is already
  // on screen, so a fresher read_at is never overwritten.
  const replaceMessage = (messageId: string, saved: Msg) =>
    setMessages((prev) =>
      prev.map((m) => (m.id === messageId && m.status ? saved : m)),
    );

  // The only code that writes a message. First sends and retries both use it,
  // always with the same id.
  const attemptSend = async (messageId: string, body: string) => {
    if (!myId || !conversationId) return;
    if (inFlightRef.current.has(messageId)) return;

    inFlightRef.current.add(messageId);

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

      if (!insertError && data) {
        replaceMessage(messageId, data as Msg);
        return;
      }

      if (__DEV__) {
        console.log("send failed:", insertError?.code, insertError?.message);
      }

      // 23505 = this id already exists, so an earlier attempt reached the
      // database and only its response was lost. Confirm the row really is ours
      // (same id, conversation, sender and body) before counting it as sent.
      if (insertError?.code === "23505") {
        const { data: existing, error: lookupError } = await supabase
          .from("messages")
          .select(MESSAGE_COLUMNS)
          .eq("id", messageId)
          .eq("conversation_id", conversationId)
          .eq("sender_id", myId)
          .maybeSingle();

        if (lookupError) {
          // Couldn't check (probably the network). Stay failed; a retry repeats the check.
          if (__DEV__) {
            console.log("send recovery lookup failed:", lookupError.message);
          }
        } else if (existing && (existing as Msg).body === body) {
          replaceMessage(messageId, existing as Msg);
          return;
        } else if (__DEV__) {
          console.log("send recovery: no matching row for", messageId);
        }
      }

      markFailed(messageId);
    } catch (e) {
      if (__DEV__) console.log("send threw:", String(e));
      markFailed(messageId);
    } finally {
      inFlightRef.current.delete(messageId);
    }
  };

  const handleSend = () => {
    const body = text.trim();

    if (!body || !myId || !conversationId) return;

    const messageId = makeId();

    const optimistic: Msg = {
      id: messageId,
      sender_id: myId,
      body,
      created_at: new Date().toISOString(),
      read_at: null,
      status: "sending",
    };

    // Show it immediately, clear the input
    setText("");
    setMessages((prev) => [optimistic, ...prev]);

    listRef.current?.scrollToOffset({ offset: 0, animated: true });

    attemptSend(messageId, body);
  };

  const retrySend = (messageId: string) => {
    if (inFlightRef.current.has(messageId)) return; // already being sent

    const failedMsg = messages.find((m) => m.id === messageId);

    if (!failedMsg || failedMsg.status !== "failed") return;

    // Same id, fresh local time so it sits at the bottom right away.
    // The status check runs against the latest state, so a saved row that
    // arrived since the last render is never turned back into a "sending" one.
    setMessages((prev) =>
      prev.map(
        (m): Msg =>
          m.id === messageId && m.status === "failed"
            ? { ...m, status: "sending", created_at: new Date().toISOString() }
            : m,
      ),
    );

    listRef.current?.scrollToOffset({ offset: 0, animated: true });

    attemptSend(messageId, failedMsg.body);
  };

  const canSend = text.trim().length > 0;
  const otherName = other?.display_name?.trim() || other?.username || "";

  // "Seen" belongs to your newest SAVED message, and only once it has been read.
  // Sending and failed bubbles are skipped. If that message is unread, nothing is
  // marked, so sending something new moves "Seen" off the older one.
  let seenId: string | null = null;
  for (const m of messages) {
    if (m.sender_id === myId && !m.status) {
      if (m.read_at) seenId = m.id;
      break;
    }
  }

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
          onPress={goBack}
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
          onPress={goBack}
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
            // Inverted list: the "end" is the top of the screen, so reaching it
            // loads older messages. After a failure, only the retry row loads again.
            onEndReached={() => {
              if (!olderFailed) loadOlder();
            }}
            onEndReachedThreshold={0.5}
            ListFooterComponent={
              // In an inverted list the footer sits at the top of the screen
              loadingOlder ? (
                <View className="items-center py-4">
                  <ActivityIndicator color="#d2432e" />
                </View>
              ) : olderFailed ? (
                <Pressable
                  onPress={loadOlder}
                  accessibilityRole="button"
                  className="items-center px-6 py-4 active:opacity-70"
                >
                  <Text className="text-center font-nunito-semibold text-caption text-error">
                    {"Couldn't load earlier messages. Tap to retry"}
                  </Text>
                </Pressable>
              ) : null
            }
            renderItem={({ item, index }) => {
              const newer = messages[index - 1]; // shown below this one
              const older = messages[index + 1]; // shown above this one

              return (
                <MessageBubble
                  body={item.body}
                  mine={item.sender_id === myId}
                  time={formatTime(item.created_at)}
                  status={item.status}
                  seen={item.id === seenId}
                  onRetry={() => retrySend(item.id)}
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
              onChangeText={setText}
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
