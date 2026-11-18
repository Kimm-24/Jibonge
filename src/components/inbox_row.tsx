// src/components/inbox_row.tsx
import Avatar from "@/components/avatar";
import { formatInboxTime } from "@/lib/format_time";
import { Pressable, Text, View } from "react-native";

export type InboxItem = {
  conversation_id: string;
  other_user_id: string;
  other_username: string;
  other_display_name: string | null;
  other_avatar_color: string | null;
  last_message_at: string | null;
  last_message_preview: string | null;
  unread_count: number;
};

type InboxRowProps = {
  item: InboxItem;
  onPress: () => void;
};

const InboxRow = ({ item, onPress }: InboxRowProps) => {
  const name = item.other_display_name?.trim() || item.other_username;
  const unread = item.unread_count > 0;

  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      accessibilityLabel={`Chat with ${name}${
        unread ? `, ${item.unread_count} unread` : ""
      }`}
      className="flex-row items-center gap-3 px-4 py-3 active:bg-background"
    >
      <Avatar name={name} seed={item.other_user_id} size={52} />

      <View className="flex-1">
        <View className="flex-row items-center justify-between gap-2">
          <Text
            numberOfLines={1}
            className={`flex-1 text-label text-ink ${
              unread ? "font-nunito-bold" : "font-nunito-semibold"
            }`}
          >
            {name}
          </Text>
          <Text className="font-nunito-regular text-caption text-ink-muted">
            {formatInboxTime(item.last_message_at)}
          </Text>
        </View>

        <View className="mt-0.5 flex-row items-center justify-between gap-2">
          <Text
            numberOfLines={1}
            className={`flex-1 text-body ${
              unread
                ? "font-nunito-bold text-ink"
                : "font-nunito-regular text-ink-muted"
            }`}
          >
            {item.last_message_preview ?? ""}
          </Text>
          {unread ? (
            <View className="min-w-[22px] items-center rounded-full bg-highlight px-1.5 py-0.5">
              <Text className="font-nunito-bold text-caption text-on-highlight">
                {item.unread_count > 99 ? "99+" : item.unread_count}
              </Text>
            </View>
          ) : null}
        </View>
      </View>
    </Pressable>
  );
};

export default InboxRow;
