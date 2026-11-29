# Photos in Blob Storage instead of Cloudinary

## The question

Why move the app's photos from Cloudinary to Azure Blob Storage, and how does it work without any key?

## Why a new storage account, not the Terraform state one

The state account (`stws2tfmywblwo`, from `bootstrap/`) already exists. The photos still got their own account (`stws2imgmywgi5l`) because the two have opposite needs:

| | Terraform state account | Photos account |
|---|---|---|
| Holds | Terraform state, which contains the database passwords | Public-facing photos |
| Who may reach it | You and the pipeline, from wherever they run | Only the app (and you, to check) |
| Firewall | Open (default Allow), so Terraform works from any network | Deny, except the AKS subnet and your IP |
| Shared keys | Enabled (the backend uses Entra ID, but the setting was left default) | Disabled |
| Lifecycle | Created first and destroyed last, outside `envs/dev` | Part of `envs/dev`, destroyed and rebuilt with it |

Putting photos in the state account would mean either closing its firewall (breaking Terraform) or leaving it open to the app's network, and giving the app's identity a role on the account that holds the secrets, even if scoped to one container. A destroy of `envs/dev` also could not clean up photos stored in a bootstrap-owned account. An extra storage account costs nothing at rest; you pay for what is stored and read.

A single account would be a reasonable choice for a smaller project, with a role scoped to one container. Keeping them apart is the safer default, and it is what the original plan said ("separate accounts").

Verified after apply: the photos account has shared keys disabled, anonymous access off, firewall default Deny with the AKS subnet and one IP allowed, TLS 1.2, versioning on, 7-day soft delete, and roles of Blob Data Contributor (the app's managed identity) and Blob Data Reader (you) on the one container.

## What changed

| Part | Before | After |
|---|---|---|
| Where photos live | Cloudinary (external service, needs its own credentials) | A private container `shelter-images` in an Azure storage account |
| How the app writes | `cloudinary()->uploadApi()->upload()` in three controllers and the seeders | `App\Support\ImageStore`, which uses Laravel's Storage facade and the `images` disk |
| How browsers see photos | Direct Cloudinary URLs | The app streams each image from `/media/{path}` |
| Credentials | Cloudinary URL with API key and secret | None. The pod's Workload Identity is the only thing Azure checks |

![Storage apply](../evidence/Screenshot%202026-11-27%20211101.png)
*Apply of the storage module for the photos: 4 added, 1 changed, 0 destroyed, including the role assignment on the container. Resource IDs are blurred.*


## How the access works

```
pod (service account shelter/shelter-app)
  -> the cluster signs a token for that service account
  -> Entra ID checks it against the federated credential and issues a token for the managed identity
  -> the app presents that token to Blob Storage
  -> Azure checks the role: Storage Blob Data Contributor on the shelter-images container only
```

No account key exists: `shared_access_key_enabled = false` on the storage account, and the only identities with a role are the app (read, write, delete) and you (read, to check uploads). Anonymous access is off (`allow_nested_items_to_be_public = false`), and the storage firewall admits only the AKS subnet (through a service endpoint) and your IP.

![Pod environment before](../evidence/Screenshot%202026-11-27%20211504.png)
*The running pod's environment before the change: only `APP_ENV` and `IMAGES_DISK`, with no Azure variables.*

![Rollout](../evidence/Screenshot%202026-11-27%20211509.png)
*Argo CD refreshed and the pods rolling over to the new Deployment.*

![Pod environment after](../evidence/Screenshot%202026-11-27%20211521.png)
*After the rollout the pod has the Workload Identity variables and `IMAGES_DISK=images`. The client and tenant IDs are blurred.*


## Why the app serves the images

The container is private, so a browser cannot fetch a blob directly. The options were:

| Option | Trade-off |
|---|---|
| **The app streams each image (chosen)** | Storage stays fully private and keyless. Costs a little app CPU and memory. |
| Public-read container | Simplest code, but anyone with a URL can view the files, and stray-report photos may show people or places. |
| Private plus signed (SAS) links | No proxy load, but storage must be reachable from the internet and the code is more complex. |

The `/media` route skips the whole `web` middleware group. That stack checks the status of all five databases and starts a session, which would run once per image on a page with many photos. It returns `Cache-Control: public, max-age=86400`, and only serves paths in the folders the app writes to (`animal_images`, `animals`, `reports`) with an image extension. Anything else is a 404.

![The `/media` route](../evidence/Screenshot%202026-11-27%20214606.png)
*`curl -I` on `/media`: 404 for an empty path, 200 with `image/jpeg` and cache headers for `animal_images/cat1.jpg`, then `az storage blob list` over the container.*


## What the stored path looks like

`image.image_path` now holds the blob path with its extension, for example `animals/animal_7_my_cat_1.png`. Cloudinary stored an id with no extension, so an old id is not servable: the model shows the bundled placeholder instead. Nothing in this cluster has old ids, because the database was seeded fresh.

File names are sanitised to letters, digits, dot, dash and underscore. Uploads from the rescue form are now prefixed with the animal id, because two animals could otherwise upload a photo with the same file name and overwrite each other (Cloudinary had the same problem).

## Development without Azure

`IMAGES_DISK` defaults to `local`, which stores photos on the machine. Set `IMAGES_DISK=images` (and `AZURE_STORAGE_ACCOUNT`) only where Azure is available. The tests use `Storage::fake('images')` through `Tests\Concerns\FakesImageStorage`.

## What was verified, and what was not

Checked in a container without any database or Azure: storing a file, its URL, serving it through the real route (200, correct type, identical bytes, no cookie), 404 for a missing file, path traversal, a folder that is not allowed, a `.php` name and an old Cloudinary id, deletion, and that the Azure driver accepts the `workload_identity` configuration.

**Not verified:** a real read or write against Azure, and the updated test suite (it needs real databases). Both come after the storage account is applied and the new image is running.

![Blob write, read, delete](../evidence/Screenshot%202026-11-27%20211625.png)
*`Storage::disk("images")` put, get and delete from `php artisan tinker` in the pod, printing `ok` and `deleted`.*

![Report with photos](../evidence/Screenshot%202026-11-27%20212050.png)
*The admin view of report #40 with its two photos, served from Blob Storage through `/media`. The reporter's email is blurred.*

![Photo in the lightbox](../evidence/Screenshot%202026-11-27%20212242.png)
*One of the report's photos opened full size.*

![Report submitted](../evidence/Screenshot%202026-11-27%20212426.png)
*A report submitted through the form: "Report submitted successfully!"*

![My Reports list](../evidence/Screenshot%202026-11-27%20212456.png)
**My Reports* listing the new report #201 with an image thumbnail.*

![Uploaded photo](../evidence/Screenshot%202026-11-27%20212501.png)
*The photo uploaded through the form, opened from report #201 and served by the app.*


## Also changed along the way

- The cluster ConfigMap now sets `APP_ENV: staging`. In `production` the app forces `https://` on every URL (written for a TLS-terminating proxy), which breaks a plain-HTTP port-forward.
- The old fallback image URL pointed to an external placeholder service. It is now the app's own `/images/placeholder-animal.png`.
