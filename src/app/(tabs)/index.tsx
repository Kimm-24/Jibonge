// src/app/(tabs)/index.tsx  (placeholder Inbox with the "+" button; real list comes in Week 2)
import { Ionicons } from "@expo/vector-icons";
import { useRouter } from "expo-router";
import { Pressable, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

const Inbox = () => {
  const router = useRouter();
  const insets = useSafeAreaInsets();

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

      <View className="flex-1 items-center justify-center pb-16">
        <Text className="font-nunito-bold text-heading text-ink">
          No chats yet
        </Text>
        <Text className="mt-1 font-nunito-regular text-body text-ink-muted">
          Tap + to start one.
        </Text>
      </View>
    </View>
  );
};

export default Inbox;
