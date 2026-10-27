import AuthLayout from "@/components/auth_layout";
import Button from "@/components/button";
import FormField from "@/components/form_field";
import { Link } from "expo-router";
import { useState } from "react";
import { Pressable, Text, View } from "react-native";

const SignUp = () => {
  const [username, setUsername] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [usernameError, setUsernameError] = useState("");

  const handleSignUp = () => {
    // temporary: fake a taken username to check the error layout
    setUsernameError("That username is taken. Try another?");
  };

  return (
    <AuthLayout
      title="Create your account"
      subtitle="Pick a username so your friends can find you."
    >
      <FormField
        placeholder="Username"
        value={username}
        onChangeText={setUsername}
        autoCapitalize="none"
        autoCorrect={false}
        error={usernameError}
        onFocus={() => setUsernameError("")}
      />
      <View className="h-3" />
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
      />

      <View className="h-6" />
      <Button title="Create account" onPress={handleSignUp} />

      <View className="mt-6 flex-row justify-center">
        <Text className="font-nunito-regular text-body text-ink-muted">
          Already have an account?{" "}
        </Text>
        <Link href="/log_in" replace asChild>
          <Pressable>
            <Text className="font-nunito-bold text-body text-primary">
              Log in
            </Text>
          </Pressable>
        </Link>
      </View>
    </AuthLayout>
  );
};

export default SignUp;
