// src/app/new_chat.tsx
import Avatar from "@/components/avatar";
import Button from "@/components/button";
import { supabase } from "@/lib/supabase";
import { Ionicons } from "@expo/vector-icons";
import { useRouter } from "expo-router";
import { useEffect, useRef, useState } from "react";
import {
  ActivityIndicator,
  Alert,
  FlatList,
  Pressable,
  Text,
  TextInput,
  View,
} from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

type Person = {
  id: string;
  username: string;
  display_name: string | null;
};

const DEBOUNCE_MS = 300;
const MAX_RESULTS = 20;

// These characters are syntax in the filter string we send, so drop them from the query.
const cleanQuery = (raw: string) => raw.replace(/[%*,()\\]/g, "").trim();

const NewChat = () => {
  const router = useRouter();
  const insets = useSafeAreaInsets();

  // Back if there is somewhere to go back to. After a browser reload on this
  // URL there is no history, so go to the Inbox instead.
  const goBack = () => {
    if (router.canGoBack()) router.back();
    else router.replace("/");
  };

  const [query, setQuery] = useState("");
  const [results, setResults] = useState<Person[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [openingId, setOpeningId] = useState<string | null>(null);

  // Lets us ignore a slow response that arrives after a newer search started
  const requestId = useRef(0);
  // Ref, not state, so two taps in the same instant can't both pass the guard
  const openingRef = useRef(false);

  const search = async (term: string) => {
    const id = ++requestId.current;
    setLoading(true);
    setError("");

    try {
      const { data: sessionData } = await supabase.auth.getSession();
      const myId = sessionData.session?.user.id;

      let request = supabase
        .from("profiles")
        .select("id, username, display_name")
        .or(`username.ilike.%${term}%,display_name.ilike.%${term}%`)
        .order("username")
        .limit(MAX_RESULTS);
      if (myId) request = request.neq("id", myId); // never show yourself

      const { data, error: queryError } = await request;
      if (id !== requestId.current) return;

      if (queryError) {
        setError(
          "Couldn't search right now. Check your connection and try again.",
        );
        setResults([]);
        return;
      }
      setResults(data ?? []);
    } catch {
      if (id !== requestId.current) return;
      setError("Network error. Check your connection and try again.");
      setResults([]);
    } finally {
      if (id === requestId.current) setLoading(false);
    }
  };

  // Debounce: search only after the user pauses typing.
  // The empty-query branch resets state immediately on purpose, so results and
  // errors clear the moment the box is emptied.
  /* eslint-disable react-hooks/set-state-in-effect */
  useEffect(() => {
    // Any change to the query invalidates a search still in flight, including
    // one that started before the user kept typing. Its late response is ignored.
    requestId.current++;

    const term = cleanQuery(query);

    if (!term) {
      setResults([]);
      setError("");
      setLoading(false);
      return;
    }

    setLoading(true);
    const timer = setTimeout(() => search(term), DEBOUNCE_MS);
    return () => clearTimeout(timer);
  }, [query]);
  /* eslint-enable react-hooks/set-state-in-effect */

  const openChat = async (person: Person) => {
    if (openingRef.current) return; // blocks double taps, even in the same instant
    openingRef.current = true;
    setOpeningId(person.id);

    let navigated = false;

    try {
      const { data, error: rpcError } = await supabase.rpc(
        "get_or_create_conversation",
        { other_user_id: person.id },
      );

      if (rpcError || !data) {
        Alert.alert(
          "Couldn't open chat",
          "Something went wrong. Check your connection and try again.",
        );
        return;
      }

      // replace, so Back from the chat returns to the Inbox and not to this search
      router.replace({
        pathname: "/chat/[id]",
        params: { id: data as string },
      });
      navigated = true;
    } catch {
      Alert.alert(
        "Couldn't open chat",
        "Something went wrong. Check your connection and try again.",
      );
    } finally {
      // After a successful navigation this screen is on its way out but still
      // visible during the transition, so it stays locked. Unlock only on failure.
      if (!navigated) {
        openingRef.current = false;
        setOpeningId(null);
      }
    }
  };

  const term = cleanQuery(query);

  const renderBody = () => {
    if (!term) {
      return (
        <View className="items-center px-8 pt-16">
          <Text className="text-center font-nunito-regular text-body text-ink-muted">
            Search for someone by name or username.
          </Text>
        </View>
      );
    }

    if (loading) {
      return (
        <View className="items-center pt-16">
          <ActivityIndicator color="#d2432e" />
        </View>
      );
    }

    if (error) {
      return (
        <View className="items-center px-8 pt-16">
          <Text className="mb-6 text-center font-nunito-regular text-body text-ink">
            {error}
          </Text>
          <Button title="Try again" onPress={() => search(term)} />
        </View>
      );
    }

    if (results.length === 0) {
      return (
        <View className="items-center px-8 pt-16">
          <Text className="text-center font-nunito-regular text-body text-ink-muted">
            No one found for “{term}”.
          </Text>
        </View>
      );
    }

    return (
      <FlatList
        data={results}
        keyExtractor={(item) => item.id}
        keyboardShouldPersistTaps="handled"
        keyboardDismissMode="on-drag"
        contentContainerStyle={{ paddingBottom: insets.bottom + 16 }}
        ListHeaderComponent={
          <Text className="px-5 pb-2 pt-4 font-nunito-semibold text-caption text-ink-muted">
            People
          </Text>
        }
        renderItem={({ item }) => {
          const name = item.display_name?.trim() || item.username;
          const opening = openingId === item.id;
          return (
            <Pressable
              onPress={() => openChat(item)}
              disabled={!!openingId}
              accessibilityRole="button"
              className="flex-row items-center gap-3 border-b border-line px-5 py-3 active:bg-surface"
            >
              <Avatar name={name} seed={item.id} />
              <View className="flex-1">
                <Text
                  className="font-nunito-semibold text-body text-ink"
                  numberOfLines={1}
                >
                  {name}
                </Text>
                <Text
                  className="font-nunito-regular text-caption text-ink-muted"
                  numberOfLines={1}
                >
                  @{item.username}
                </Text>
              </View>
              {opening ? <ActivityIndicator color="#d2432e" /> : null}
            </Pressable>
          );
        }}
      />
    );
  };

  return (
    <View className="flex-1 bg-background" style={{ paddingTop: insets.top }}>
      {/* Header */}
      <View className="flex-row items-center gap-1 px-3 pb-3 pt-2">
        <Pressable
          onPress={goBack}
          accessibilityRole="button"
          accessibilityLabel="Go back"
          hitSlop={8}
          className="p-2"
        >
          <Ionicons name="chevron-back" size={26} color="#3b2a25" />
        </Pressable>
        <Text className="font-nunito-bold text-heading text-ink">New chat</Text>
      </View>

      {/* Search field */}
      <View className="mx-5 mb-2 h-12 flex-row items-center rounded-full border border-line bg-surface px-4">
        <Ionicons name="search" size={20} color="#836863" />
        <TextInput
          value={query}
          onChangeText={setQuery}
          placeholder="Search by name or username"
          placeholderTextColor="#836863"
          autoFocus
          autoCapitalize="none"
          autoCorrect={false}
          returnKeyType="search"
          className="ml-2 flex-1 font-nunito-regular text-body text-ink"
        />
        {query.length > 0 ? (
          <Pressable
            onPress={() => setQuery("")}
            accessibilityRole="button"
            accessibilityLabel="Clear search"
            hitSlop={8}
          >
            <Ionicons name="close-circle" size={20} color="#836863" />
          </Pressable>
        ) : null}
      </View>

      {renderBody()}
    </View>
  );
};

export default NewChat;
