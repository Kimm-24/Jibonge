import { useState } from "react";
import { Text, TextInput, TextInputProps, View } from "react-native";

type FormFieldProps = TextInputProps & {
  error?: string;
};

const FormField = ({
  error,
  onFocus,
  onBlur,
  editable = true,
  multiline = false,
  ...inputProps
}: FormFieldProps) => {
  const [focused, setFocused] = useState(false);

  const borderColor = error
    ? "border-error"
    : focused
      ? "border-ink"
      : "border-line";
  const inputSize = multiline ? "min-h-32 py-3" : "h-14";
  const textColor = editable ? "text-ink" : "text-ink-muted opacity-60";

  return (
    <View className="w-full">
      <TextInput
        {...inputProps}
        editable={editable}
        multiline={multiline}
        onFocus={(e) => {
          setFocused(true);
          onFocus?.(e);
        }}
        onBlur={(e) => {
          setFocused(false);
          onBlur?.(e);
        }}
        placeholderTextColor="#836863"
        className={`w-full rounded-button border bg-surface px-4 font-nunito-regular text-body ${inputSize} ${textColor} ${borderColor}`}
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
