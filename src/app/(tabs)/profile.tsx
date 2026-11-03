// src/app/(tabs)/profile.tsx  (Day 1: view mode + working Log out)
// Log out relies on Stack.Protected in the root layout to send the user to Log in.

import Button from "@/components/button";
import { supabase } from "@/lib/supabase";
import type { User } from "@supabase/supabase-js";
import { useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import { ActivityIndicator, Alert, Pressable, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

type Profile = {
  id: string;
  username: string;
  display_name: string | null; // rename if your column differs
  bio: string | null; // rename if your column differs
};

const getInitials = (name: string) => {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "?";
  const first = parts[0][0];
  const last = parts.length > 1 ? parts[parts.length - 1][0] : "";
  return (first + last).toUpperCase();
};

const formatJoined = (iso?: string) => {
  if (!iso) return "";
  return new Date(iso).toLocaleDateString(undefined, {
    day: "2-digit",
    month: "short",
    year: "numeric",
  });
};

const InfoRow = ({ label, value }: { label: string; value: string }) => (
  <View className="flex-row items-center justify-between gap-4 py-4">
    <Text className="font-nunito-regular text-body text-ink-muted">
      {label}
    </Text>
    <Text
      className="shrink font-nunito-semibold text-body text-ink"
      numberOfLines={1}
    >
      {value}
    </Text>
  </View>
);

const ProfileScreen = () => {
  const insets = useSafeAreaInsets();

  const [user, setUser] = useState<User | null>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [loggingOut, setLoggingOut] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError("");

    try {
      const { data: userData, error: userError } =
        await supabase.auth.getUser();
      if (userError || !userData.user) {
        setError(
          "Couldn't load your account. Check your connection and try again.",
        );
        return;
      }
      setUser(userData.user);

      const { data, error: profileError } = await supabase
        .from("profiles")
        .select("id, username, display_name, bio")
        .eq("id", userData.user.id)
        .maybeSingle();

      if (profileError || !data) {
        setError(
          "Couldn't load your profile. Check your connection and try again.",
        );
        return;
      }
      setProfile(data as Profile);
    } catch {
      setError("Network error. Check your connection and try again.");
    } finally {
      setLoading(false);
    }
  }, []);

  // Reload on focus so Week 3 edits show up without extra wiring
  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  const doLogOut = async () => {
    if (loggingOut) return; // blocks double taps
    setLoggingOut(true);
    try {
      const { error: signOutError } = await supabase.auth.signOut();
      if (signOutError) {
        Alert.alert("Couldn't log out", "Please try again.");
      }
      // On success the session becomes null and the root layout's
      // Stack.Protected moves the user to the auth screens.
    } catch {
      Alert.alert("Couldn't log out", "Check your connection and try again.");
    } finally {
      setLoggingOut(false);
    }
  };

  const confirmLogOut = () => {
    Alert.alert("Log out?", "You'll need to sign in again to see your chats.", [
      { text: "Cancel", style: "cancel" },
      { text: "Log out", style: "destructive", onPress: doLogOut },
    ]);
  };

  const logOutLink = (
    <Pressable
      onPress={confirmLogOut}
      disabled={loggingOut}
      accessibilityRole="button"
      className="mt-6 items-center py-3.5"
    >
      {loggingOut ? (
        <ActivityIndicator color="#c8372d" />
      ) : (
        <Text className="font-nunito-bold text-label text-error">Log out</Text>
      )}
    </Pressable>
  );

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

  if (error || !profile || !user) {
    return (
      <View
        className="flex-1 items-center justify-center bg-background px-6"
        style={{ paddingTop: insets.top }}
      >
        <Text className="mb-6 text-center font-nunito-regular text-body text-ink">
          {error || "Something went wrong."}
        </Text>
        <Button title="Try again" onPress={load} />
        {/* Log out stays reachable even if the profile fails to load */}
        {logOutLink}
      </View>
    );
  }

  const name = profile.display_name?.trim() || profile.username;

  return (
    <View
      className="flex-1 bg-background px-5"
      style={{ paddingTop: insets.top }}
    >
      <View className="items-center pb-6 pt-8">
        <View className="mb-4 h-24 w-24 items-center justify-center rounded-full bg-avatar-peach">
          <Text className="font-nunito-bold text-title text-ink">
            {getInitials(name)}
          </Text>
        </View>
        <Text className="font-nunito-bold text-heading text-ink">{name}</Text>
        <Text className="mt-0.5 font-nunito-regular text-body text-ink-muted">
          @{profile.username}
        </Text>
        {profile.bio ? (
          <Text
            className="mt-3 max-w-[300px] text-center font-nunito-regular text-body text-ink"
            numberOfLines={2}
          >
            {profile.bio}
          </Text>
        ) : null}

        {/* Week 3: wire this up to the editing state */}
        <Pressable
          disabled
          className="mt-5 rounded-full border border-line bg-surface px-6 py-2.5 opacity-60"
        >
          <Text className="font-nunito-semibold text-label text-ink">
            Edit profile
          </Text>
        </Pressable>
      </View>

      <View className="rounded-card bg-surface px-4">
        <InfoRow label="Email" value={user.email ?? ""} />
        <View className="h-px bg-line" />
        <InfoRow label="Joined" value={formatJoined(user.created_at)} />
      </View>

      {logOutLink}
    </View>
  );
};

export default ProfileScreen;
