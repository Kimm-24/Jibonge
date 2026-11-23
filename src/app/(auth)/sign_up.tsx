import AuthLayout from "@/components/auth_layout";
import Button from "@/components/button";
import FormField from "@/components/form_field";
import { supabase } from "@/lib/supabase";
import { Link } from "expo-router";
import { useState } from "react";
import { Pressable, Text, View } from "react-native";

const USERNAME_PATTERN = /^[a-z0-9_]{3,20}$/;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/; // basic shape check only
const USERNAME_TAKEN = "That username is taken. Try another?";
const GENERIC_ERROR =
  "Something went wrong. Check your connection and try again.";

const SignUp = () => {
  const [username, setUsername] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");

  const [usernameError, setUsernameError] = useState("");
  const [emailError, setEmailError] = useState("");
  const [passwordError, setPasswordError] = useState("");
  const [formError, setFormError] = useState("");

  const [loading, setLoading] = useState(false);

  const handleSignUp = async () => {
    if (loading) return; // blocks double taps

    // 1. Normalize
    const cleanUsername = username.trim().toLowerCase();
    const cleanEmail = email.trim();

    // reset old errors
    setUsernameError("");
    setEmailError("");
    setPasswordError("");
    setFormError("");

    // 2. Validate locally
    let hasError = false;
    if (!USERNAME_PATTERN.test(cleanUsername)) {
      setUsernameError("Use 3–20 letters, numbers or underscores.");
      hasError = true;
    }
    if (!cleanEmail) {
      setEmailError("Enter your email.");
      hasError = true;
    } else if (!EMAIL_PATTERN.test(cleanEmail)) {
      setEmailError("Enter a valid email.");
      hasError = true;
    }
    if (password.length < 6) {
      setPasswordError("Password must be at least 6 characters.");
      hasError = true;
    }
    if (hasError) return;

    setLoading(true);
    try {
      // 3. Check the username is free
      const { data: available, error: rpcError } = await supabase.rpc(
        "is_username_available",
        { check_username: cleanUsername },
      );

      if (rpcError) {
        console.log("RPC error:", rpcError);
        setFormError(GENERIC_ERROR);
        return;
      }
      if (!available) {
        setUsernameError(USERNAME_TAKEN);
        return;
      }

      // 4. Create the account (username goes to the trigger via options.data)
      const { error } = await supabase.auth.signUp({
        email: cleanEmail,
        password,
        options: { data: { username: cleanUsername } },
      });

      // 5. Handle the result
      if (error) {
        console.log("SignUp error:", error.code, error.message);
        if (error.code === "user_already_exists") {
          // Also what a person sees if an earlier attempt succeeded but its response was lost
          setEmailError(
            "An account with this email already exists. Try logging in.",
          );
        } else if (error.code === "weak_password") {
          setPasswordError("Choose a stronger password.");
        } else if (error.message.includes("Database error saving new user")) {
          // two people grabbed the same username at the same instant
          setUsernameError(USERNAME_TAKEN);
        } else {
          // Network failures come back as a returned error, not a throw
          setFormError(GENERIC_ERROR);
        }
        return;
      }

      // No redirect needed: the root layout's Stack.Protected moves the user
      // into the app as soon as the session exists.
    } catch (e) {
      console.log("Unexpected error:", e);
      setFormError(GENERIC_ERROR);
    } finally {
      setLoading(false);
    }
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
