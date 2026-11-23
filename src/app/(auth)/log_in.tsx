import AuthLayout from "@/components/auth_layout";
import Button from "@/components/button";
import FormField from "@/components/form_field";
import { supabase } from "@/lib/supabase";
import { Link } from "expo-router";
import { useState } from "react";
import { Pressable, Text, View } from "react-native";

const BAD_CREDENTIALS = "Email or password is incorrect. Please try again.";
const GENERIC_ERROR =
  "Something went wrong. Check your connection and try again.";

const LogIn = () => {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");

  const [emailError, setEmailError] = useState("");
  const [passwordError, setPasswordError] = useState("");
  const [formError, setFormError] = useState("");

  const [loading, setLoading] = useState(false);

  const handleLogIn = async () => {
    if (loading) return; // blocks double taps

    const cleanEmail = email.trim();

    setEmailError("");
    setPasswordError("");
    setFormError("");

    // Local checks
    let hasError = false;
    if (!cleanEmail) {
      setEmailError("Enter your email.");
      hasError = true;
    }
    if (!password) {
      setPasswordError("Enter your password.");
      hasError = true;
    }
    if (hasError) return;

    setLoading(true);
    try {
      const { error } = await supabase.auth.signInWithPassword({
        email: cleanEmail,
        password,
      });

      if (error) {
        if (error.code === "invalid_credentials") {
          // Deliberately vague: doesn't say which one was wrong
          setPasswordError(BAD_CREDENTIALS);
        } else {
          // Network failures come back as a returned error, not a throw
          setFormError(GENERIC_ERROR);
        }
        return;
      }

      // No redirect needed: the root layout's Stack.Protected moves the user
      // into the app as soon as the session exists.
    } catch {
      setFormError(GENERIC_ERROR);
    } finally {
      setLoading(false);
    }
  };

  return (
    <AuthLayout title="Welcome back" subtitle="Good to see you again.">
      <FormField
        placeholder="Email"
        value={email}
        onChangeText={setEmail}
        keyboardType="email-address"
        autoCapitalize="none"
        error={emailError}
        onFocus={() => setEmailError("")}
      />
      <View className="h-3" />
      <FormField
        placeholder="Password"
        value={password}
        onChangeText={setPassword}
        secureTextEntry
        error={passwordError}
        onFocus={() => setPasswordError("")}
      />

      {formError ? (
        <Text className="mt-3 font-nunito-regular text-body text-error">
          {formError}
        </Text>
      ) : null}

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
