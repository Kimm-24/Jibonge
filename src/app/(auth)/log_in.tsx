import AuthLayout from "@/components/auth_layout";
import Button from "@/components/button";
import FormField from "@/components/form_field";
import { Link } from "expo-router";
import { useState } from "react";
import { Pressable, Text, View } from "react-native";

const LogIn = () => {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");

  const handleLogIn = () => {
    // temporary: fake a failed login to check the error styling
    setError("Email or password is incorrect. Please try again.");
  };

  return (
    <AuthLayout title="Welcome back" subtitle="Good to see you again.">
      <FormField
        placeholder="Email"
        value={email}
        onChangeText={setEmail}
        keyboardType="email-address"
        autoCapitalize="none"
      />
      <View className="h-3" />
      <FormField
        placeholder="Password"
        value={password}
        onChangeText={setPassword}
        secureTextEntry
        error={error}
        onFocus={() => setError("")}
      />

      <View className="h-6" />
      <Button title="Log in" onPress={handleLogIn} />

      <View className="mt-6 flex-row justify-center">
        <Text className="font-nunito-regular text-body text-ink-muted">
          New here?{" "}
        </Text>
        <Link href="/sign_up" replace asChild>
          <Pressable>
            <Text className="font-nunito-bold text-body text-primary">
              Create an account
            </Text>
          </Pressable>
        </Link>
      </View>
    </AuthLayout>
  );
};

export default LogIn;
