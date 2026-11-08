// src/components/message_bubble.tsx
import { Text, View } from "react-native";

type MessageBubbleProps = {
  body: string;
  mine: boolean;
  time: string; // already formatted, e.g. "15:46"
  firstInRun: boolean; // first bubble of a run from the same sender: more space above
  lastInRun: boolean; // last bubble of a run: gets the small "tail" corner and the timestamp
  pending?: boolean; // still being sent
};

const MessageBubble = ({
  body,
  mine,
  time,
  firstInRun,
  lastInRun,
  pending = false,
}: MessageBubbleProps) => {
  const align = mine ? "items-end" : "items-start";
  const spacing = firstInRun ? "mt-3" : "mt-1";
  const color = mine ? "bg-primary" : "bg-bubble-received";
  const textColor = mine ? "text-on-primary" : "text-ink";
  const tail = lastInRun
    ? mine
      ? "rounded-br-bubble-tail"
      : "rounded-bl-bubble-tail"
    : "";

  return (
    <View className={`px-4 ${spacing} ${align}`}>
      <View
        className={`max-w-[80%] rounded-bubble px-4 py-2.5 ${color} ${tail} ${
          pending ? "opacity-60" : ""
        }`}
      >
        <Text className={`font-nunito-regular text-body ${textColor}`}>
          {body}
        </Text>
      </View>
      {lastInRun ? (
        <Text className="mt-1 font-nunito-regular text-caption text-ink-muted">
          {pending ? "Sending…" : time}
        </Text>
      ) : null}
    </View>
  );
};

export default MessageBubble;
