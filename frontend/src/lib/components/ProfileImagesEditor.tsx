import { useProfileImagePicker, type ProfileImageKind } from "#lib/profile-images";
import ProfileImagePicker from "./ProfileImagePicker";

function Picker({ kind }: { kind: ProfileImageKind }) {
  const picker = useProfileImagePicker(kind);
  return (
    <ProfileImagePicker kind={kind} state={picker.state} onChoose={(file) => void picker.choose(file)}
      onSave={(point, strokes) => void picker.save(point, strokes)} onRemove={() => void picker.remove()}
      onReposition={() => void picker.reposition()} onCancel={picker.reset} />
  );
}

/** Edit profile (signed-up accounts): change or remove the private and the public photo. */
export default function ProfileImagesEditor() {
  return (
    <div className="profile-images-editor" data-component="ProfileImagesEditor">
      <Picker kind="private" />
      <Picker kind="public" />
    </div>
  );
}
