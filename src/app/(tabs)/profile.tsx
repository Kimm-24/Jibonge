// src/app/(tabs)/profile.tsx  (view mode + working Log out)
// Log out relies on Stack.Protected in the root layout to send the user to Log in.

import Button from "@/components/button";
import FormField from "@/components/form_field";
import { supabase } from "@/lib/supabase";
import type { User } from "@supabase/supabase-js";
import { useFocusEffect } from "expo-router";
import { useCallback, useRef, useState } from "react";
import {
  ActivityIndicator,
  Alert,
  KeyboardAvoidingView,
  Platform,
  Pressable,
  ScrollView,
  Text,
  View,
} from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

const NETWORK_SAVE_ERROR =
  "Couldn't save. Check your connection and try again.";
const PROFILE_CHECK_ERROR = "That name or bio isn't allowed.";

type Profile = {
  id: string;
  username: string;
  display_name: string | null; // rename if your column differs
  bio: string | null; // rename if your column differs
};

type ProfileChanges = Partial<Pick<Profile, "display_name" | "bio">>;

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

// Alert.alert shows nothing on web, so the browser test client uses its own boxes.
// The app itself is mobile-only: on a phone these go straight to Alert.alert.
const showMessage = (title: string, message: string) => {
  if (Platform.OS === "web") {
    window.alert(`${title}\n\n${message}`);
    return;
  }
  Alert.alert(title, message);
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
  const [isEditing, setIsEditing] = useState(false);
  const [draftDisplayName, setDraftDisplayName] = useState("");
  const [draftBio, setDraftBio] = useState("");
  const [saving, setSaving] = useState(false);
  const [saveError, setSaveError] = useState("");

  // True once a profile has been shown. From then on, refreshes are quiet:
  // no spinner, and a failed refresh keeps what's already on screen.
  const hasLoadedRef = useRef(false);
  const isEditingRef = useRef(false);
  const profileLoadVersionRef = useRef(0);

  const load = useCallback(async () => {
    const loadVersion = ++profileLoadVersionRef.current;
    const quiet = hasLoadedRef.current;
    const isCurrentLoad = () =>
      loadVersion === profileLoadVersionRef.current && !isEditingRef.current;

    if (!quiet && isCurrentLoad()) {
      setLoading(true);
      setError("");
    }

    try {
      // The session already holds the account details, so no network call is needed
      const { data: sessionData } = await supabase.auth.getSession();
      const sessionUser = sessionData.session?.user;
      if (!sessionUser) {
        if (!quiet && isCurrentLoad()) {
          setError(
            "Couldn't load your account. Check your connection and try again.",
          );
        }
        return;
      }

      const { data, error: profileError } = await supabase
        .from("profiles")
        .select("id, username, display_name, bio")
        .eq("id", sessionUser.id)
        .maybeSingle();

      if (profileError || !data) {
        if (!quiet && isCurrentLoad()) {
          setError(
            "Couldn't load your profile. Check your connection and try again.",
          );
        } else if (quiet && isCurrentLoad() && __DEV__) {
          console.log("profile refresh failed:", profileError?.message);
        }
        return;
      }

      if (isCurrentLoad()) {
        setUser(sessionUser);
        setProfile(data as Profile);
        hasLoadedRef.current = true;
      }
    } catch {
      if (!quiet && isCurrentLoad()) {
        setError("Network error. Check your connection and try again.");
      }
    } finally {
      if (!quiet && isCurrentLoad()) setLoading(false);
    }
  }, []);

  // Reload on focus so edits show up without extra wiring
  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  const startEditing = () => {
    if (!profile) return;

    profileLoadVersionRef.current += 1;
    isEditingRef.current = true;
    setDraftDisplayName(profile.display_name ?? "");
    setDraftBio(profile.bio ?? "");
    setSaveError("");
    setIsEditing(true);
  };

  const cancelEditing = () => {
    profileLoadVersionRef.current += 1;
    isEditingRef.current = false;
    setIsEditing(false);
    setSaveError("");
  };

  const cleanDisplayName = draftDisplayName.trim();
  const displayNameIsValid =
    cleanDisplayName.length >= 1 && cleanDisplayName.length <= 40;
  const bioIsValid = draftBio.length <= 160;
  const changes: ProfileChanges = {};

  if (cleanDisplayName !== (profile?.display_name ?? "")) {
    changes.display_name = cleanDisplayName;
  }
  if (draftBio !== (profile?.bio ?? "")) {
    changes.bio = draftBio;
  }

  const hasChanges = Object.keys(changes).length > 0;
  const canSave =
    displayNameIsValid && bioIsValid && hasChanges && !saving;

  const saveProfile = async () => {
    if (!profile || !user || !canSave) return;

    setSaving(true);
    setSaveError("");

    try {
      const { data, error: updateError } = await supabase
        .from("profiles")
        .update(changes)
        .eq("id", user.id)
        .select("id, username, display_name, bio")
        .single();

      if (updateError || !data) {
        setSaveError(
          updateError?.code === "23514"
            ? PROFILE_CHECK_ERROR
            : NETWORK_SAVE_ERROR,
        );
        return;
      }

      profileLoadVersionRef.current += 1;
      setProfile(data as Profile);
      isEditingRef.current = false;
      setIsEditing(false);
    } catch {
      setSaveError(NETWORK_SAVE_ERROR);
    } finally {
      setSaving(false);
    }
  };

  const doLogOut = async () => {
    if (loggingOut) return; // blocks double taps
    setLoggingOut(true);

    try {
      // "local" ends only this phone's session. The default, "global", would
      // sign the user out of every device they are logged in on.
      await supabase.auth.signOut({ scope: "local" });
    } catch (e) {
      if (__DEV__) console.log("sign out threw:", String(e));
    }

    // Don't trust the call's result: check whether the session is really gone.
    // If it is, Stack.Protected is already moving the user to Log in.
    let stillSignedIn = true;
    try {
      const { data } = await supabase.auth.getSession();
      stillSignedIn = !!data.session;
    } catch {
      // can't tell, so treat it as still signed in
    }

    if (stillSignedIn) {
      showMessage("Couldn't log out", "Check your connection and try again.");
    }
    setLoggingOut(false);
  };

  const confirmLogOut = () => {
    const message = "You'll need to sign in again to see your chats.";

    if (Platform.OS === "web") {
      if (window.confirm(`Log out?\n\n${message}`)) doLogOut();
      return;
    }

    Alert.alert("Log out?", message, [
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

  if (isEditing) {
    return (
      <KeyboardAvoidingView
        className="flex-1 bg-background"
        style={{ paddingTop: insets.top }}
        behavior={Platform.OS === "ios" ? "padding" : "height"}
      >
        <ScrollView
          className="flex-1 px-5"
          contentContainerStyle={{ paddingBottom: Math.max(insets.bottom, 24) }}
          keyboardShouldPersistTaps="handled"
        >
          <View className="pb-6 pt-8">
            <Text className="font-nunito-bold text-heading text-ink">
              Edit profile
            </Text>
          </View>

          <View className="mb-5">
            <Text className="mb-2 font-nunito-semibold text-label text-ink">
              Display name
            </Text>
            <FormField
              value={draftDisplayName}
              onChangeText={(value) => {
                setDraftDisplayName(value);
                if (saveError) setSaveError("");
              }}
              maxLength={40}
              autoCapitalize="words"
              placeholder="Display name"
            />
          </View>

          <View className="mb-5">
            <Text className="mb-2 font-nunito-semibold text-label text-ink">
              Bio
            </Text>
            <FormField
              value={draftBio}
              onChangeText={(value) => {
                setDraftBio(value);
                if (saveError) setSaveError("");
              }}
              multiline
              maxLength={160}
              textAlignVertical="top"
              placeholder="Tell people a little about yourself"
            />
            <Text className="mt-1 text-right font-nunito-regular text-caption text-ink-muted">
              {draftBio.length}/160
            </Text>
          </View>

          <View className="mb-5">
            <Text className="mb-2 font-nunito-semibold text-label text-ink">
              Username
            </Text>
            <FormField
              value={`@${profile.username}`}
              editable={false}
              accessibilityLabel="Username, cannot be edited"
            />
          </View>

          {saveError ? (
            <Text className="mb-4 font-nunito-regular text-body text-error">
              {saveError}
            </Text>
          ) : null}

          <Button
            title="Save changes"
            onPress={saveProfile}
            loading={saving}
            disabled={!canSave}
          />
          <Pressable
            onPress={cancelEditing}
            disabled={saving}
            accessibilityRole="button"
            accessibilityState={{ disabled: saving }}
            className="mt-4 items-center py-3.5 active:opacity-80"
          >
            <Text className="font-nunito-semibold text-label text-ink">
              Cancel
            </Text>
          </Pressable>
        </ScrollView>
      </KeyboardAvoidingView>
    );
  }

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

        <Pressable
          onPress={startEditing}
          accessibilityRole="button"
          className="mt-5 rounded-full border border-line bg-surface px-6 py-2.5 active:opacity-80"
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
