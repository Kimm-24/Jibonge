// src/components/avatar.tsx
import { Text, View } from "react-native";

// Full class names so NativeWind can see them at build time
const COLORS = [
  "bg-avatar-peach",
  "bg-avatar-butter",
  "bg-avatar-mint",
  "bg-avatar-lavender",
];

const hash = (s: string) => {
  let h = 0;
  for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) >>> 0;
  return h;
};

export const getInitials = (name: string) => {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "?";
  const first = parts[0][0];
  const last = parts.length > 1 ? parts[parts.length - 1][0] : "";
  return (first + last).toUpperCase();
};

type AvatarProps = {
  name: string;
  seed: string; // user id: keeps each person's color stable
  size?: number;
};

const Avatar = ({ name, seed, size = 48 }: AvatarProps) => {
  const color = COLORS[hash(seed) % COLORS.length];

  return (
    <View
      className={`items-center justify-center rounded-full ${color}`}
      style={{ width: size, height: size }}
    >
      <Text
        className="font-nunito-bold text-ink"
        style={{ fontSize: Math.round(size * 0.38) }}
      >
        {getInitials(name)}
      </Text>
    </View>
  );
};

export default Avatar;
