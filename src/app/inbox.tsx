import { supabase } from "@/lib/supabase";
import { Pressable, Text, View } from "react-native";

export default function Inbox() {
  return (
    <View className="flex-1 items-center justify-center">
      <Text>Inbox</Text>
      <Pressable onPress={() => supabase.auth.signOut()} className="mt-6">
        <Text>Log out (temporary)</Text>
      </Pressable>
    </View>
  );
}
