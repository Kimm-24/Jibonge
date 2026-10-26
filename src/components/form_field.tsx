import { useState } from "react";
import { Text, TextInput, TextInputProps, View } from "react-native";

type FormFieldProps = TextInputProps & {
  error?: string;
};

const FormField = ({
  error,
  onFocus,
  onBlur,
  ...inputProps
}: FormFieldProps) => {
  const [focused, setFocused] = useState(false);

  const borderColor = error
    ? "border-error"
    : focused
      ? "border-ink"
      : "border-line";

  return (
    <View className="w-full">
      <TextInput
        {...inputProps}
        onFocus={(e) => {
          setFocused(true);
          onFocus?.(e);
        }}
        onBlur={(e) => {
          setFocused(false);
          onBlur?.(e);
        }}
        placeholderTextColor="#836863"
        className={`h-14 w-full rounded-button border bg-surface px-4 font-nunito-regular text-body text-ink ${borderColor}`}
      />
      {error ? (
        <Text className="mt-1 font-nunito-regular text-caption text-error">
          {error}
        </Text>
      ) : null}
    </View>
  );
};

export default FormField;
