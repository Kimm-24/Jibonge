import { ReactNode } from "react";
import { ScrollView, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

type AuthLayoutProps = {
  title: string;
  subtitle: string;
  children: ReactNode;
};

const AuthLayout = ({ title, subtitle, children }: AuthLayoutProps) => {
  const insets = useSafeAreaInsets();

  return (
    <View className="flex-1 bg-background" style={{ paddingTop: insets.top }}>
      {/* Top band */}
      <View className="items-center justify-center py-10">
        <Text className="font-nunito-bold text-title text-ink">Jibonge</Text>
        {/* avatar cluster comes later */}
      </View>

      {/* White card */}
      <View className="flex-1 rounded-t-sheet bg-surface">
        <ScrollView
          keyboardShouldPersistTaps="handled"
          contentContainerStyle={{
            paddingHorizontal: 24,
            paddingTop: 32,
            paddingBottom: insets.bottom + 16,
          }}
        >
          <Text className="font-nunito-bold text-title text-ink">{title}</Text>
          <Text className="mb-6 mt-1 font-nunito-regular text-body text-ink-muted">
            {subtitle}
          </Text>
          {children}
        </ScrollView>
      </View>
    </View>
  );
};

export default AuthLayout;
