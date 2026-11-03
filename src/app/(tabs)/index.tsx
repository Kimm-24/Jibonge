import { Text, View } from "react-native";

const Inbox = () => {
  return (
    <View className="flex-1 items-center justify-center bg-background">
      <Text className="font-nunito-bold text-heading text-ink">Chats</Text>
      <Text className="mt-1 font-nunito-regular text-body text-ink-muted">
        Your conversations will show up here.
      </Text>
    </View>
  );
};

export default Inbox;
