// src/components/message_bubble.tsx
import { Ionicons } from "@expo/vector-icons";
import { Pressable, Text, View } from "react-native";

type MessageBubbleProps = {
  body: string;
  mine: boolean;
  time: string; // already formatted, e.g. "15:46"
  firstInRun: boolean; // first bubble of a run from the same sender: more space above
  lastInRun: boolean; // last bubble of a run: gets the small "tail" corner and the timestamp
  status?: "sending" | "failed"; // local only: absent once the message is saved
  seen?: boolean; // your newest saved message, and the other person has read it
  onRetry?: () => void; // called when a failed bubble is tapped
};

const MessageBubble = ({
  body,
  mine,
  time,
  firstInRun,
  lastInRun,
  status,
  seen = false,
  onRetry,
}: MessageBubbleProps) => {
  const align = mine ? "items-end" : "items-start";
  const spacing = firstInRun ? "mt-3" : "mt-1";

  const isSending = status === "sending";
  const isFailed = status === "failed";
  const showSeen = seen && mine && !isSending && !isFailed;

  const color = isFailed
    ? "border border-error bg-surface"
    : mine
      ? "bg-primary"
      : "bg-bubble-received";

  const textColor = isFailed
    ? "text-ink"
    : mine
      ? "text-on-primary"
      : "text-ink";

  const tail = lastInRun
    ? mine
      ? "rounded-br-bubble-tail"
      : "rounded-bl-bubble-tail"
    : "";

  const bubble = (
    <View
      className={`rounded-bubble px-4 py-2.5 ${color} ${tail} ${
        isSending ? "opacity-60" : ""
      }`}
    >
      <Text className={`font-nunito-regular text-body ${textColor}`}>
        {body}
      </Text>
    </View>
  );

  // Failed: shown on every failed bubble, not only the last of a run.
  // Seen: also shown regardless of the run, because it must not be hidden.
  // Otherwise: sending/time only under the last bubble of a run.
  const caption = isFailed ? (
    <View className="mt-1 flex-row items-center gap-1">
      <Ionicons name="alert-circle" size={14} color="#c8372d" />
      <Text className="font-nunito-regular text-caption text-error">
        Not sent · Tap to retry
      </Text>
    </View>
  ) : showSeen ? (
    <Text className="mt-1 font-nunito-regular text-caption text-ink-muted">
      {time} · Seen
    </Text>
  ) : lastInRun ? (
    <Text className="mt-1 font-nunito-regular text-caption text-ink-muted">
      {isSending ? "Sending…" : time}
    </Text>
  ) : null;

  return (
    <View className={`px-4 ${spacing} ${align}`}>
      {isFailed ? (
        // Bubble and caption are one tap target, and the width cap sits on it
        <Pressable
          onPress={onRetry}
          disabled={!onRetry}
          accessibilityRole="button"
          accessibilityLabel="Message not sent. Tap to retry."
          className={`max-w-[80%] active:opacity-70 ${align}`}
        >
          {bubble}
          {caption}
        </Pressable>
      ) : (
        <View className={`max-w-[80%] ${align}`}>
          {bubble}
          {caption}
        </View>
      )}
    </View>
  );
};

export default MessageBubble;
